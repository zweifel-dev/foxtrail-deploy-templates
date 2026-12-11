#!/usr/bin/env bash
# Public-repository hygiene. Scans every file git tracks or would add (not the
# ignored ones) and fails on:
#   - a PEM block (a private key or certificate pasted into a file)
#   - a 12-digit number (an AWS account id) other than 111122223333, the
#     account id AWS's own documentation uses
#   - an email address outside example.com and foxtrail.tech, the product's
#     own public domain (test/ is exempt: its files hold
#     only generated test values)
#   - an em-dash
# It also lists the places still waiting for the owner (owner_marker below),
# without failing.

# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
cd "$REPO_ROOT" || exit 1

# Built from parts so this file does not match its own patterns.
dashes='-----'
pem_pattern="${dashes}BEGIN [A-Z0-9 ]+${dashes}"
emdash="$(printf '\xe2\x80\x94')"
allowed_account='111122223333'
owner_marker='OWNER INPUT ''NEEDED'

mapfile -t files < <(git ls-files --cached --others --exclude-standard | sort -u)
existing=()
for f in "${files[@]}"; do
  [[ -f "$f" ]] && existing+=("$f")
done

problems=0
report() {
  echo "$1"
  problems=$((problems + 1))
}

while IFS= read -r hit; do
  report "PEM block: $hit"
done < <(grep -InE -- "$pem_pattern" "${existing[@]}" || true)

while IFS= read -r hit; do
  file="${hit%%:*}"
  rest="${hit#*:}"
  number="${rest#*:}"
  [[ "$number" == "$allowed_account" ]] && continue
  report "12-digit number (account id?): $file:${rest%%:*}: $number"
done < <(grep -InoE '\b[0-9]{12}\b' "${existing[@]}" || true)

email_files=()
for f in "${existing[@]}"; do
  [[ "$f" == test/* ]] || email_files+=("$f")
done
while IFS= read -r hit; do
  address="${hit##*:}"
  domain="${address#*@}"
  domain="${domain,,}"
  if [[ "$domain" == "example.com" || "$domain" == *.example.com || "$domain" == "foxtrail.tech" ]]; then
    continue
  fi
  report "email outside example.com and foxtrail.tech: $hit"
done < <(grep -InoE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' "${email_files[@]}" || true)

while IFS= read -r hit; do
  report "em-dash: ${hit%%:*}:$(cut -d: -f2 <<<"$hit")"
done < <(grep -In -- "$emdash" "${existing[@]}" || true)

if [[ "$problems" -gt 0 ]]; then
  fail "public-repository hygiene: $problems problem(s) above"
fi
echo "public-repository hygiene: ${#existing[@]} files scanned, no problems"

owner_lines="$(grep -In -- "$owner_marker" "${existing[@]}" || true)"
if [[ -n "$owner_lines" ]]; then
  echo "Still waiting for the owner (not a failure):"
  printf '%s\n' "$owner_lines" | sed 's/^/  /'
fi
