#!/usr/bin/env python3
"""Apply and destroy a root module against a local moto server.

A smoke test, not a compliance test: it proves that a stack's resources can
be planned on an empty account, created in dependency order, and torn down
again with test_mode = true - none of which `terraform validate` or the
offline invariant tests can show. moto does not enforce IAM or KMS key
policies and accepts requests real AWS would reject, so a pass says nothing
about whether AWS would accept the stack.

Gaps in moto are listed in tests/moto/unsupported.txt with the reason:
resources moto cannot create are left out with -target, and resources it can
create but not delete are removed from state before the destroy. The run
prints both lists.

The root module is copied to a sibling directory (.moto-<name>) so a
developer's own terraform.tfvars, state, and .terraform are never read or
touched; the copy sits at the same depth, so relative module sources resolve.

Usage:
    python tests/moto/smoke.py examples/doc-intake [-var name=value ...]

Expects moto_server on http://localhost:5000 (started with
MOTO_IAM_LOAD_MANAGED_POLICIES=true) and terraform on PATH. If the root
module has a certificate_arn variable, a certificate is requested from
moto's ACM first and passed in.
"""

from __future__ import annotations

import fnmatch
import json
import re
import shutil
import subprocess
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
MOTO = "http://localhost:5000"


def run(cmd: list[str], cwd: Path, capture: bool = False) -> subprocess.CompletedProcess:
    shown = " ".join(cmd[:3]) + (" ..." if len(cmd) > 3 else "")
    print(f"+ {shown}", flush=True)
    return subprocess.run(cmd, cwd=cwd, text=True, capture_output=capture, check=False)


def gap_patterns() -> tuple[list[str], list[str]]:
    """Return (skip, keep_on_destroy) address patterns from unsupported.txt."""
    skip, keep = [], []
    for line in (HERE / "unsupported.txt").read_text(encoding="utf-8").splitlines():
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        kind, pattern = line.split(None, 1)
        if kind == "skip":
            skip.append(pattern)
        elif kind == "keep-on-destroy":
            keep.append(pattern)
        else:
            raise SystemExit(f"unsupported.txt: unknown kind {kind!r} in line {line!r}")
    return skip, keep


def matches(address: str, patterns: list[str]) -> bool:
    return any(fnmatch.fnmatchcase(address, p) for p in patterns)


def moto_reset() -> None:
    req = urllib.request.Request(f"{MOTO}/moto-api/reset", method="POST")
    urllib.request.urlopen(req, timeout=10).read()


def moto_certificate(region: str) -> str:
    import boto3  # installed with moto[server]

    acm = boto3.client(
        "acm",
        region_name=region,
        endpoint_url=MOTO,
        aws_access_key_id="test",
        aws_secret_access_key="test",
    )
    return acm.request_certificate(DomainName="smoke.example.com")["CertificateArn"]


def prepare(source: Path) -> Path:
    """Copy the root module's .tf files to .moto-<name> and add the moto provider override."""
    work = source.parent / f".moto-{source.name}"
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir()
    for f in source.glob("*.tf"):
        shutil.copy2(f, work / f.name)
    lock = source / ".terraform.lock.hcl"
    if lock.exists():
        shutil.copy2(lock, work / lock.name)

    template = (HERE / "provider_override.tf.tmpl").read_text(encoding="utf-8")
    override = template
    main_tf = "".join(f.read_text(encoding="utf-8") for f in source.glob("*.tf"))
    for alias in re.findall(r'alias\s*=\s*"([^"]+)"', main_tf):
        # One moto server answers for every region, so aliased providers
        # (the recovery region in cross-region-dr) get the same endpoints.
        body = template.split('provider "aws" {', 1)[1]
        override += f'\nprovider "aws" {{\n  alias = "{alias}"' + body
    (work / "moto_override.tf").write_text(override, encoding="utf-8", newline="\n")
    return work


def destroy(work: Path, keep_patterns: list[str], tf_vars: list[str]) -> bool:
    # Resources moto can create but not delete leave state first, so the rest
    # of the stack is still torn down and checked.
    state = run(["terraform", "state", "list"], work, capture=True).stdout.split()
    kept = [a for a in state if matches(a, keep_patterns)]
    if kept:
        print(f"\nNot destroyed (moto cannot delete): {', '.join(kept)}")
        run(["terraform", "state", "rm", *kept], work, capture=True)
    result = run(["terraform", "destroy", "-auto-approve", "-input=false", "-no-color", *tf_vars], work)
    if result.returncode:
        return False
    left = run(["terraform", "state", "list"], work, capture=True).stdout.strip()
    if left:
        print(f"\nResources left in state after destroy:\n{left}")
        return False
    return True


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    source = (ROOT / sys.argv[1]).resolve()
    tf_vars = sys.argv[2:]
    skip_patterns, keep_patterns = gap_patterns()

    work = prepare(source)
    try:
        moto_reset()
        variables = "".join(f.read_text(encoding="utf-8") for f in work.glob("variables.tf"))
        if re.search(r'variable\s+"certificate_arn"', variables):
            tf_vars = [*tf_vars, "-var", f"certificate_arn={moto_certificate('us-east-1')}"]

        if run(["terraform", "init", "-backend=false", "-input=false", "-no-color"], work, capture=True).returncode:
            print("SMOKE FAIL: terraform init")
            return 1

        plan_file = "moto.tfplan"
        if run(["terraform", "plan", "-input=false", "-no-color", f"-out={plan_file}", *tf_vars], work).returncode:
            print(f"\nSMOKE FAIL: {source.name}: plan")
            return 1
        shown = run(["terraform", "show", "-json", plan_file], work, capture=True)
        changes = json.loads(shown.stdout).get("resource_changes", [])
        addresses = [c["address"] for c in changes if c["mode"] == "managed"]

        skipped = [a for a in addresses if matches(a, skip_patterns)]
        targets = [a for a in addresses if a not in skipped]
        print(f"\n{len(addresses)} resources planned; {len(skipped)} skipped as unsupported by moto:")
        for a in skipped:
            print(f"  - {a}")
        print()

        apply = run(
            ["terraform", "apply", "-auto-approve", "-input=false", "-no-color",
             *[f"-target={a}" for a in targets], *tf_vars],
            work,
        )
        if apply.returncode:
            print(f"\nSMOKE FAIL: {source.name}: apply")
            destroy(work, keep_patterns, tf_vars)
            return 1

        if not destroy(work, keep_patterns, tf_vars):
            print(f"\nSMOKE FAIL: {source.name}: destroy")
            return 1

        print(f"\nSMOKE PASS: {source.name}: {len(targets)} resources created and destroyed "
              f"({len(skipped)} skipped, see the lists above)")
        return 0
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
