#!/bin/bash
# Regression gate using huzpsb/JavaObfuscatorTest - a small, self-contained
# test program purpose-built to probe exactly the things obfuscators tend
# to break (inheritance, reflection, annotations, class loading, a thrown
# exception's trace). It's a standalone program, run with "java -jar", so
# the output is compared against the plain jar's output directly.
#
# The "reflects" test packages look up their own classes, resources and
# member counts by literal name/shape, so for the ZKM step they are kept
# as-is: names are kept, and the features that add members or rewrite
# bodies are excluded for them.
#
# Test 2.8 (Sec) calls System.setSecurityManager, which JDK 24+ rejects, so
# it fails on the plain, unobfuscated jar there and carries no signal; it is
# compared against that baseline rather than required to say PASS.
#
# usage: regression-javaobfuscatortest.sh <jnic-jar> [zkm-jar]
set -e
SCRIPT_DIR=$(CDPATH= cd "$(dirname "$0")" && pwd)

abs() { case "$1" in /*) echo "$1" ;; "") echo "" ;; *) echo "$(pwd)/$1" ;; esac; }
JNIC_JAR=$(abs "$1")
if [ -z "$JNIC_JAR" ] || [ ! -f "$JNIC_JAR" ]; then
    echo "usage: $0 <path to jnic jar> [path to zkm jar]" >&2
    exit 1
fi
ZKM_JAR=$(abs "$2")
if [ -n "$ZKM_JAR" ] && [ ! -f "$ZKM_JAR" ]; then
    echo "zkm jar not found: $ZKM_JAR" >&2
    exit 1
fi

cd "$SCRIPT_DIR"
. ./lib.sh

JOT_URL="https://raw.githubusercontent.com/huzpsb/JavaObfuscatorTest/master/bench/bin/TEST.jar"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/baseline" "$WORK/result"

echo "downloading JavaObfuscatorTest..." >&2
curl -fsSL -o "$WORK/TEST.jar" "$JOT_URL"
[ -s "$WORK/TEST.jar" ] || { echo "download produced an empty file" >&2; exit 1; }

INPUT="$WORK/TEST.jar"
# skipped when reusing an already-translated jar (JNIC_USE_TRANSLATED): it
# was already obfuscated and translated once, on whichever host produced it.
if [ -z "${JNIC_USE_TRANSLATED:-}" ] && [ -n "$ZKM_JAR" ]; then
    echo "obfuscating JavaObfuscatorTest with every ZKM feature..." >&2
    zkm_obfuscate_standalone "$ZKM_JAR" "$WORK/TEST.jar" "$WORK/TEST-zkm.jar" "$WORK" || exit 1
    INPUT="$WORK/TEST-zkm.jar"
fi

echo "translating JavaObfuscatorTest with every JNIC feature..." >&2
jnic_obfuscate "$JNIC_JAR" "$SCRIPT_DIR/all-features.xml" "$INPUT" "$WORK/TEST-out.jar" "$WORK" || exit 1

normalize() {
    sed -E \
        -e '/^WARNING: /d' \
        -e '/^$/d' \
        -e 's/Calc: [0-9]+ms/Calc: Nms/' \
        -e 's/^(Test 2\.8: Sec).*/\1 (ignored - breaks on an unobfuscated baseline too)/'
}

# Test 1.6 (Pool) is a thread-pool timing check that fails now and then on
# the plain, unobfuscated jar too, so a mismatch is only reported if it
# repeats across three attempts.
cp "$WORK/TEST.jar" "$WORK/baseline/"
cp "$WORK/TEST-out.jar" "$WORK/result/"
for attempt in 1 2 3; do
    echo "running the baseline and the translated jar (attempt $attempt)..." >&2
    BASELINE_OUT=$(cd "$WORK/baseline" && java -jar TEST.jar 2>&1) || true
    RESULT_OUT=$(cd "$WORK/result" && java -jar TEST-out.jar 2>&1) || true
    DIFF=$(diff <(echo "$BASELINE_OUT" | normalize) <(echo "$RESULT_OUT" | normalize)) && break
done
if [ -n "$DIFF" ]; then
    echo "translated output differs from the plain baseline:" >&2
    echo "$DIFF" >&2
    exit 1
fi
echo "$RESULT_OUT"
echo "JavaObfuscatorTest regression passed" >&2
