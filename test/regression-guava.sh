#!/bin/sh
# Same gate as regression-commons-lang.sh, against Guava instead - a second,
# independently-authored large real-world library, so the regression isn't
# tuned to one codebase's particular code shapes.
#
# usage: regression-guava.sh <jnic-jar> [zkm-jar]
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

GUAVA_VERSION=33.4.0-jre
GUAVA_URL="https://repo1.maven.org/maven2/com/google/guava/guava/${GUAVA_VERSION}/guava-${GUAVA_VERSION}.jar"
M2=https://repo1.maven.org/maven2

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

fetch() { # url dest
    curl -fsSL -o "$2" "$1"
    [ -s "$2" ] || { echo "download of $1 produced an empty file" >&2; exit 1; }
}

echo "downloading guava ${GUAVA_VERSION}..." >&2
fetch "$GUAVA_URL" "$WORK/guava.jar"
# compile-only dependencies guava's classes reference (annotations, the
# failureaccess split-out); they must resolve but are not obfuscated
mkdir -p "$WORK/deps"
fetch $M2/com/google/guava/failureaccess/1.0.2/failureaccess-1.0.2.jar "$WORK/deps/failureaccess.jar"
fetch $M2/com/google/code/findbugs/jsr305/3.0.2/jsr305-3.0.2.jar "$WORK/deps/jsr305.jar"
fetch $M2/org/checkerframework/checker-qual/3.43.0/checker-qual-3.43.0.jar "$WORK/deps/checker-qual.jar"
fetch $M2/com/google/errorprone/error_prone_annotations/2.36.0/error_prone_annotations-2.36.0.jar "$WORK/deps/error_prone.jar"
fetch $M2/com/google/j2objc/j2objc-annotations/3.0.0/j2objc-annotations-3.0.0.jar "$WORK/deps/j2objc.jar"
DEPS_CP=$(ls "$WORK"/deps/*.jar | tr '\n' "$CP_SEP" | sed "s/[$CP_SEP]\$//")
DEPS_REL=$(cd "$WORK" && ls deps/*.jar | tr '\n' "$CP_SEP" | sed "s/[$CP_SEP]\$//")

echo "compiling smoke test against the original jar..." >&2
javac -cp "$WORK/guava.jar" -d "$WORK" GuavaSmoke.java

INPUT="$WORK/guava.jar"
# skipped when reusing an already-translated jar (JNIC_USE_TRANSLATED): it
# was already obfuscated and translated once, on whichever host produced it.
if [ -z "${JNIC_USE_TRANSLATED:-}" ] && [ -n "$ZKM_JAR" ]; then
    echo "obfuscating guava with every ZKM feature..." >&2
    zkm_obfuscate_library_kept_api "$ZKM_JAR" "$WORK/guava.jar" "com/google/common" \
        "$WORK/guava-zkm.jar" "$WORK/ChangeLog.txt" "$WORK" "$DEPS_CP" || exit 1
    INPUT="$WORK/guava-zkm.jar"
fi

echo "translating guava with every JNIC feature..." >&2
jnic_obfuscate "$JNIC_JAR" "$SCRIPT_DIR/all-features.xml" "$INPUT" "$WORK/guava-out.jar" "$WORK" || exit 1

echo "running the smoke test against the result..." >&2
OUTPUT=$(cd "$WORK" && java -cp "guava-out.jar${CP_SEP}${DEPS_REL}${CP_SEP}." GuavaSmoke 2>&1) || {
    echo "smoke test failed:" >&2
    echo "$OUTPUT" >&2
    exit 1
}
echo "$OUTPUT"
case "$OUTPUT" in
    *SMOKE-OK*) echo "guava regression passed" >&2 ;;
    *) echo "smoke test did not report success" >&2; exit 1 ;;
esac
