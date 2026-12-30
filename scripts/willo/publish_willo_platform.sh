#!/usr/bin/env bash
# One platform of a Willo release, from the public willo.yml's publish (Windows) and publish-mac (Mac) jobs:
#   scripts/publish_willo_platform.sh win|mac DIR PROOF FILE
# DIR is download-artifact's folder of this platform's artifacts (every attempt's: the newest is taken), PROOF and FILE
# the proof and the file in it. Env: GH_TOKEN, GH_REPO, TAG, VERSION, REF (the release's Willo commit), NOTES, SIGNED.
# For Windows (LOR-1984 pre-exposure signed QA gate), SOURCE_RUN_ID, EXPECTED_SHA256, QA_RECEIPT_FILE, and
# QA_RECEIPT_SHA256 are required and verified fail-closed against the exact downloaded bytes, proof, and trusted PASS
# receipt (same signed bytes, commit, run, attempt, and Authenticode thumbprint) before release_staging.py runs.
# Optional for Mac promote: SOURCE_RUN_ID, SOURCE_RUN_ATTEMPT, EXPECTED_SHA256.
set -euo pipefail
platform="$1" dir="$2" proof="$3" file="$4"
# The newest attempt's folder (willo-0.31.2-2 over -1), or nothing; never a failed pipeline (bash -eo pipefail).
# download-artifact puts a lone match straight into the path, with no folder of its own (10/31, 0.34.0's first publish:
# "no willo-0.34.0-* artifact" beside a downloaded willo-0.34.0-1), so then the path is the folder.
newest="$(python3 - "$dir" "$VERSION" <<'PY'
import pathlib, re, sys
root, ver = pathlib.Path(sys.argv[1]), sys.argv[2]
pat = re.compile(rf"^[^/]+-{re.escape(ver)}-(\d+)$")
hits = []
if root.is_dir():
    for entry in root.iterdir():
        if entry.is_dir():
            m = pat.fullmatch(entry.name)
            if m:
                hits.append((int(m.group(1)), str(entry)))
if hits:
    hits.sort(key=lambda item: item[0])
    print(hits[-1][1])
PY
)"
if [ -z "$newest" ] && [ -n "$(ls -A "$dir" 2>/dev/null)" ]; then newest="$dir"; fi
[ -n "$newest" ] && [ -f "$newest/$proof" ] || { echo "::error::no $platform artifact for $VERSION in $dir"; exit 1; }
[ -f "$newest/$file" ] || { echo "::error::no $file in $newest"; exit 1; }

verified="$(python3 - "$platform" "$newest/$proof" "$newest/$file" <<'PY'
import hashlib, json, os, pathlib, re, shlex, sys

platform, proof_path, file_path = sys.argv[1], pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])
hex64 = re.compile(r"^[0-9a-f]{64}$")
hex40 = re.compile(r"^[0-9a-f]{40}$")

def fail(msg: str) -> None:
    print(f"::error::{msg}", file=sys.stderr)
    raise SystemExit(1)

def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

if platform not in ("win", "mac"):
    fail(f"unsupported platform: {platform!r}")

try:
    proof_bytes = proof_path.read_bytes()
    proof = json.loads(proof_bytes.decode("utf-8-sig"))
except (OSError, ValueError) as exc:
    fail(f"unreadable proof {proof_path}: {exc}")
proof_file_sha = hashlib.sha256(proof_bytes).hexdigest()

want_producer = "willo" if platform == "win" else "mac"
if proof.get("version") != 1 or proof.get("producer") != want_producer:
    fail(f"proof producer mismatch: got {proof.get('producer')!r}, expected {want_producer!r}")

assets = proof.get("assets")
if not isinstance(assets, list) or len(assets) != 1 or assets[0].get("name") != file_path.name:
    fail(f"proof assets do not match {file_path.name}")
proof_sha = str(assets[0].get("sha256") or "").lower()
if not hex64.fullmatch(proof_sha):
    fail(f"proof asset sha256 invalid: {proof_sha!r}")

actual_sha = sha256_file(file_path)
if actual_sha != proof_sha:
    fail(f"{file_path.name} byte SHA-256 ({actual_sha}) != proof SHA-256 ({proof_sha})")

ref = os.environ.get("REF", "").strip().lower()
proof_ref = str(proof.get("companionRef") or "").strip().lower()
if not hex40.fullmatch(ref) or proof_ref != ref:
    fail(f"proof companionRef ({proof_ref}) != requested REF ({ref})")

binding = proof.get("binding") if isinstance(proof.get("binding"), dict) else {}
gh_repo = os.environ.get("GH_REPO", "").strip()
tag = os.environ.get("TAG", "").strip()
if gh_repo and binding.get("repository") != gh_repo:
    fail(f"proof binding.repository ({binding.get('repository')}) != GH_REPO ({gh_repo})")
if tag and binding.get("tag") != tag:
    fail(f"proof binding.tag ({binding.get('tag')}) != TAG ({tag})")

proof_commit = str(binding.get("sourceCommit") or "").strip().lower()
proof_run = str(binding.get("runId") or "").strip()
proof_attempt = str(binding.get("runAttempt") or "").strip()
if not hex40.fullmatch(proof_commit) or not proof_run.isdigit() or not proof_attempt.isdigit():
    fail(f"proof binding invalid: {binding!r}")
folder_m = re.fullmatch(rf"^[^/]+-{re.escape(os.environ.get('VERSION', ''))}-(\d+)$", proof_path.parent.name)
if folder_m and int(folder_m.group(1)) != int(proof_attempt):
    fail(f"proof binding.runAttempt ({proof_attempt}) != artifact folder attempt ({folder_m.group(1)})")

source_run = os.environ.get("SOURCE_RUN_ID", "").strip()
source_attempt = os.environ.get("SOURCE_RUN_ATTEMPT", "").strip()
expected_sha = os.environ.get("EXPECTED_SHA256", "").strip().lower()
qa_receipt_sha = os.environ.get("QA_RECEIPT_SHA256", "").strip().lower()
qa_receipt_file = os.environ.get("QA_RECEIPT_FILE", "").strip()
signed_req = os.environ.get("SIGNED", "false").strip().lower() == "true"

if platform == "win":
    if not gh_repo:
        fail("Windows publish requires GH_REPO to bind pre-exposure QA source")
    if not source_run.isdigit():
        fail("Windows publish requires SOURCE_RUN_ID from a staged pre-exposure QA run (LOR-1984)")
    if proof_run != source_run:
        fail(f"Windows proof binding.runId ({proof_run}) != SOURCE_RUN_ID ({source_run})")
    if not hex64.fullmatch(expected_sha):
        fail("Windows publish requires 64-hex EXPECTED_SHA256 from pre-exposure signed QA (LOR-1984)")
    if expected_sha != actual_sha:
        fail(f"Windows {file_path.name} SHA-256 ({actual_sha}) != EXPECTED_SHA256 ({expected_sha})")
    if not hex64.fullmatch(qa_receipt_sha):
        fail("Windows publish requires 64-hex QA_RECEIPT_SHA256 from pre-exposure signed QA (LOR-1984)")
    if not qa_receipt_file:
        fail("Windows publish requires trusted QA_RECEIPT_FILE (LOR-1984)")
    receipt_path = pathlib.Path(qa_receipt_file)
    if not receipt_path.is_file() or receipt_path.is_symlink():
        fail(f"Windows trusted QA_RECEIPT_FILE missing or not a regular file: {receipt_path}")
    try:
        receipt_bytes = receipt_path.read_bytes()
        receipt = json.loads(receipt_bytes.decode("utf-8"))
    except (OSError, ValueError) as exc:
        fail(f"unreadable trusted QA receipt {receipt_path}: {exc}")
    if not isinstance(receipt, dict):
        fail("trusted QA receipt must be a JSON object")
    actual_receipt_sha = hashlib.sha256(receipt_bytes).hexdigest()
    if actual_receipt_sha != qa_receipt_sha:
        fail(f"trusted QA receipt SHA-256 ({actual_receipt_sha}) != QA_RECEIPT_SHA256 ({qa_receipt_sha})")
    if receipt.get("schema") != "willo-remote-qa-summary/v1":
        fail(f"trusted QA receipt schema invalid: {receipt.get('schema')!r}")
    if str(receipt.get("verdict") or "").upper() != "PASS":
        fail(f"trusted QA receipt verdict is not PASS: {receipt.get('verdict')!r}")
    if receipt.get("only") != "both":
        fail(f"trusted QA receipt must cover both precheck and spoken replay (got only={receipt.get('only')!r})")
    results = receipt.get("results") if isinstance(receipt.get("results"), dict) else {}
    pre = results.get("precheck") if isinstance(results.get("precheck"), dict) else {}
    sp = results.get("spoken_replay") if isinstance(results.get("spoken_replay"), dict) else {}
    aud = results.get("packaged_audit") if isinstance(results.get("packaged_audit"), dict) else {}
    if type(pre.get("exit_code")) is not int or pre.get("exit_code") != 0 or str(pre.get("verdict") or "").upper() != "PASS" or pre.get("unverified_paths") != []:
        fail(f"trusted QA receipt precheck did not cleanly PASS: {pre!r}")
    if type(sp.get("exit_code")) is not int or sp.get("exit_code") != 0 or str(sp.get("verdict") or "").upper() != "PASS":
        fail(f"trusted QA receipt spoken_replay did not PASS: {sp!r}")
    if type(aud.get("exit_code")) is not int or aud.get("exit_code") != 0 or str(aud.get("verdict") or "").upper() != "PASS":
        fail(f"trusted QA receipt packaged_audit did not PASS: {aud!r}")
    r_git = receipt.get("git") if isinstance(receipt.get("git"), dict) else {}
    if str(r_git.get("sha") or "").strip().lower() != ref:
        fail(f"trusted QA receipt git.sha ({r_git.get('sha')!r}) != requested REF ({ref})")
    cand = receipt.get("candidate") if isinstance(receipt.get("candidate"), dict) else {}
    want_src = f"willo-run:{gh_repo}#{source_run}"
    if cand.get("pre_exposure") is not True or cand.get("source") != want_src or str(cand.get("build_id") or "") != source_run:
        fail(f"trusted QA receipt candidate source/run mismatch: {cand!r}")
    if str(cand.get("run_attempt") or "").strip() != proof_attempt:
        fail(f"trusted QA receipt run_attempt ({cand.get('run_attempt')!r}) != proof runAttempt ({proof_attempt})")
    if str(cand.get("installer_sha256") or "").strip().lower() != actual_sha:
        fail(f"trusted QA receipt installer_sha256 ({cand.get('installer_sha256')!r}) != Willo-Setup.exe ({actual_sha})")
    if str(cand.get("proof_sha256") or "").strip().lower() != proof_file_sha:
        fail(f"trusted QA receipt proof_sha256 ({cand.get('proof_sha256')!r}) != willo-proof.json ({proof_file_sha})")
    sig = proof.get("signature") if isinstance(proof.get("signature"), dict) else {}
    if signed_req:
        proof_tp = str(sig.get("thumbprint") or "").strip().upper()
        if sig.get("status") != "Valid" or not proof_tp:
            fail(f"Windows proof signature not Valid (status={sig.get('status')!r}, thumbprint={proof_tp!r})")
        auth = cand.get("authenticode") if isinstance(cand.get("authenticode"), dict) else {}
        if auth.get("verified_on_vm") is not True or auth.get("status") != "Valid" or str(auth.get("thumbprint") or "").strip().upper() != proof_tp:
            fail(f"trusted QA receipt on-VM Authenticode proof mismatch: {auth!r} vs proof thumbprint {proof_tp!r}")
else:
    if source_run:
        if not source_run.isdigit() or proof_run != source_run:
            fail(f"Mac proof binding.runId ({proof_run}) != SOURCE_RUN_ID ({source_run})")
    if expected_sha:
        if not hex64.fullmatch(expected_sha) or expected_sha != actual_sha:
            fail(f"Mac {file_path.name} SHA-256 ({actual_sha}) != EXPECTED_SHA256 ({expected_sha})")

if source_attempt:
    if not source_attempt.isdigit() or int(source_attempt) < int(proof_attempt):
        fail(f"SOURCE_RUN_ATTEMPT ({source_attempt}) must be digits >= proof runAttempt ({proof_attempt})")
    effective_attempt = source_attempt
else:
    effective_attempt = proof_attempt

print(f"PROOF_COMMIT={shlex.quote(proof_commit)}")
print(f"PROOF_RUN_ID={shlex.quote(proof_run)}")
print(f"PROOF_ATTEMPT={shlex.quote(proof_attempt)}")
print(f"PROOF_FILE_SHA256={shlex.quote(proof_file_sha)}")
print(f"EFFECTIVE_ATTEMPT={shlex.quote(effective_attempt)}")
print(f"VERIFIED_SHA256={shlex.quote(actual_sha)}")
PY
)"
eval "$verified"

notes=() signed=() qa_args=()
if [ -n "${NOTES:-}" ]; then printf '%s\n' "$NOTES" > "$dir/notes.md"; notes=(--notes "$dir/notes.md"); fi
if [ "${SIGNED:-false}" = true ]; then signed=(--signed); fi
if [ "$platform" = win ]; then
  qa_args=(--qa-receipt-sha256 "$QA_RECEIPT_SHA256" --qa-proof-sha256 "$PROOF_FILE_SHA256" --qa-run-attempt "$PROOF_ATTEMPT")
fi
python3 "${RELEASE_STAGING_PY:-$(dirname "$0")/release_staging.py}" \
  --commit "$PROOF_COMMIT" --run "$PROOF_RUN_ID" --attempt "$EFFECTIVE_ATTEMPT" \
  willo-release --platform "$platform" \
  --manifest "$newest/$proof" --root "$newest/$file" --companion-ref "$REF" --output "$dir/metadata" \
  "${notes[@]}" "${signed[@]}" "${qa_args[@]}"
echo "Published $file (sha256: $VERIFIED_SHA256) on https://github.com/$GH_REPO/releases/tag/$TAG (not Latest)" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
