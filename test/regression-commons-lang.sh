#!/bin/sh
# Regression gate: translates Apache Commons Lang, a large, complex, real-world
# library, with every JNIC feature on (with a ZKM jar as the second argument,
# obfuscates it with every ZKM feature first). Then runs a smoke program
# against the result to prove it is not just loadable but functionally
# correct.
#
# usage: regression-commons-lang.sh <jnic-jar> [zkm-jar]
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

# Pinned so this is reproducible. If Maven Central ever drops this version,
# bump it here.
CL_VERSION=3.17.0
CL_URL="https://repo1.maven.org/maven2/org/apache/commons/commons-lang3/${CL_VERSION}/commons-lang3-${CL_VERSION}.jar"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

echo "downloading commons-lang3 ${CL_VERSION}..." >&2
curl -fsSL -o "$WORK/commons-lang3.jar" "$CL_URL"
[ -s "$WORK/commons-lang3.jar" ] || { echo "download produced an empty file" >&2; exit 1; }

echo "compiling smoke test against the original jar..." >&2
javac -cp "$WORK/commons-lang3.jar" -d "$WORK" CommonsLangSmoke.java

INPUT="$WORK/commons-lang3.jar"
# skipped when reusing an already-translated jar (JNIC_USE_TRANSLATED): it
# was already obfuscated and translated once, on whichever host produced it.
if [ -z "${JNIC_USE_TRANSLATED:-}" ] && [ -n "$ZKM_JAR" ]; then
    echo "obfuscating commons-lang3 with every ZKM feature..." >&2
    zkm_obfuscate_library_kept_api "$ZKM_JAR" "$WORK/commons-lang3.jar" "org/apache/commons/lang3" \
        "$WORK/commons-lang3-zkm.jar" "$WORK/ChangeLog.txt" "$WORK" || exit 1
    INPUT="$WORK/commons-lang3-zkm.jar"
fi

echo "translating commons-lang3 with every JNIC feature..." >&2
jnic_obfuscate "$JNIC_JAR" "$SCRIPT_DIR/all-features.xml" "$INPUT" "$WORK/commons-lang3-out.jar" "$WORK" || exit 1

echo "running the smoke test against the result..." >&2
OUTPUT=$(cd "$WORK" && java -cp "commons-lang3-out.jar${CP_SEP}." CommonsLangSmoke 2>&1) || {
    echo "smoke test failed:" >&2
    echo "$OUTPUT" >&2
    exit 1
}
echo "$OUTPUT"
case "$OUTPUT" in
    *SMOKE-OK*) echo "commons-lang3 regression passed" >&2 ;;
    *) echo "smoke test did not report success" >&2; exit 1 ;;
esac
