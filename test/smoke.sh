#!/bin/sh
# Smoke gate: compiles Smoke.java, runs it, translates it with every JNIC
# feature on (with a ZKM jar as the second argument, obfuscates it with ZKM
# first), and checks the result runs and prints the same output as the plain
# program.
#
# usage: smoke.sh <jnic-jar> [zkm-jar]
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

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

echo "compiling Smoke.java..." >&2
javac -d "$WORK" Smoke.java
(cd "$WORK" && jar cfe Smoke.jar Smoke .)
EXPECTED=$(cd "$WORK" && java -jar Smoke.jar | sed '/^WARNING: /d; /^$/d')
echo "plain: $EXPECTED" >&2

INPUT="$WORK/Smoke.jar"
# skipped when reusing an already-translated jar (JNIC_USE_TRANSLATED): it
# was already obfuscated and translated once, on whichever host produced it.
if [ -z "${JNIC_USE_TRANSLATED:-}" ] && [ -n "$ZKM_JAR" ]; then
    echo "obfuscating Smoke with every ZKM feature..." >&2
    cat > "$WORK/smoke.zkm" <<EOF
open "$WORK/Smoke.jar";

exclude Smoke;

obfuscate
    obfuscateFlow = aggressive
    encryptStringLiterals = flowObfuscate
    encryptIntegerConstants = aggressive
    encryptLongConstants = normal
    exceptionObfuscation = heavy
    methodParameterChanges = flowObfuscate
    autoReflectionHandling = normal;
saveAll "$WORK/Smoke-zkm.jar";
EOF
    (cd "$WORK" && java -jar "$ZKM_JAR" -v "$WORK/smoke.zkm") > "$WORK/zkm.log" 2>&1 || {
        echo "zkm obfuscation failed:" >&2
        tail -40 "$WORK/zkm.log" >&2
        exit 1
    }
    [ -f "$WORK/Smoke-zkm.jar" ] || { echo "no obfuscated jar produced" >&2; exit 1; }
    INPUT="$WORK/Smoke-zkm.jar"
fi

echo "translating Smoke with every JNIC feature..." >&2
jnic_obfuscate "$JNIC_JAR" "$SCRIPT_DIR/all-features.xml" "$INPUT" "$WORK/Smoke-out.jar" "$WORK" || exit 1

echo "running the translated jar..." >&2
ACTUAL=$(cd "$WORK" && java -jar Smoke-out.jar 2>&1 | sed '/^WARNING: /d; /^$/d')
echo "$ACTUAL"
if [ "$ACTUAL" != "$EXPECTED" ]; then
    echo "output differs: expected '$EXPECTED', got '$ACTUAL'" >&2
    exit 1
fi
echo "smoke passed" >&2
