#!/usr/bin/env bash
# Lab 10 Ex5 - write outputs/lab-10-s3-readiness.txt for the S3 configuration lab.
# Re-runnable. Reads only; the one file it writes is git-ignored.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT"
# shellcheck disable=SC1091
source "$REPO_ROOT/configs/course.env"
# shellcheck disable=SC1091
source "$REPO_ROOT/configs/lab-01.env" 2>/dev/null || true
# shellcheck disable=SC1091
source "$REPO_ROOT/configs/lab-10.env" 2>/dev/null || true

BUCKET="${USMS_BUCKET_NAME:-usms-student-data}"
OUT=outputs/lab-10-s3-readiness.txt
NOTIF() { aws s3api get-bucket-notification-configuration --bucket "$BUCKET" --query "$1" --output text; }

{
  echo "# Lab 10 -> S3 configuration lab: what it inherits"
  echo "bucket                     : $BUCKET"
  echo "bucket ARN                 : arn:aws:s3:::$BUCKET"
  echo "objects under transcripts/ : $(aws s3api list-objects-v2 --bucket "$BUCKET" --prefix transcripts/ --query 'length(Contents)' --output text)"
  echo "notification id            : $(NOTIF 'LambdaFunctionConfigurations[0].Id')"
  echo "notification target        : $(NOTIF 'LambdaFunctionConfigurations[0].LambdaFunctionArn')"
  echo "notification filter        : $(NOTIF 'LambdaFunctionConfigurations[0].Filter.Key.FilterRules[].[Name,Value]' | tr -d '\r' | tr '\t\n' '= ')"
  echo "functions (published versions):"
  for fn in usms-edge-viewer-request usms-edge-origin-response usms-transcript-notifier; do
    echo "  $fn : $(aws lambda list-versions-by-function --function-name "$fn" \
        --query "Versions[?Version!='\$LATEST'].Version" --output text)"
  done
  echo "cloudfront supported       : $(aws cloudfront list-distributions >/dev/null 2>&1 && echo yes || echo no)"
  echo "bucket policy applied      : $(aws s3api get-bucket-policy --bucket "$BUCKET" >/dev/null 2>&1 && echo 'YES - unexpected' || echo 'no - correct, the S3 configuration lab applies it')"
  echo "draft policy check (pt 2)  : $(grep '^RESULT' outputs/lab-10-policy-validation.txt 2>/dev/null || echo 'not run yet')"
} | tr -d '\r' > "$OUT"

cat "$OUT"
