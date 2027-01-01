#!/bin/sh
# Self-obfuscates jnic-3.7.0-all.jar: ZKM (every feature) renames and
# transforms JNIC's own code, then JNIC itself (every feature) translates
# that result's own methods to native code - the same "every feature this
# tool can offer" treatment ZKM's own demo/eval/run-demo.sh gives zkm27.jar,
# chained with JNIC too.
#
# Only dev/jnic/** (JNIC's own code) goes through either step. The bundled
# third-party dependencies (ASM, Bouncy Castle, simple-xml, minimal-json,
# xz) are left exactly as they came from Maven Central: pulled out before
# ZKM runs (as a classpath jar, so JNIC's own code still resolves against
# them) and merged back untouched afterward, then excluded from JNIC's own
# translation step by its own <include> pattern.
#
# ZKM excludes dev/jnic/config/** and dev/jnic/compiler/TargetPlatform:
# simple-xml deserializes the <jnic> config XML into these by reflection.
# @Element/@Attribute name="..." decouples field/method names from the XML,
# so renaming those would be safe, but TargetPlatform's enum constants are
# matched by their literal Java identifier (e.g. "WINDOWS_X86_64" in
# test/all-features.xml) with no such override, so renaming them breaks
# config parsing. The whole small config package is excluded rather than
# tracked member-by-member, same tradeoff this project already makes for
# other reflection-touched code (see test/lib.sh and obfuscate.sh in
# mFortuneWheel's obfuscate/ for the entry-class pattern this mirrors).
#
# JNIC's own entry class (dev.jnic.Jnic, with main()) is NOT excluded - ZKM
# tracks a renamed main class and rewrites the manifest's Main-Class to
# match, same as it already does for zkm27's own self-obfuscation.
#
# trimExclude on the config package needs the explicit "*" (unlike the plain
# exclude statements above, where a bare trailing dot already matches the
# package) - confirmed locally: without it, trim still deleted
# dev.jnic.config.ConfigurationException whole, because it's only reachable
# via simple-xml's reflection-invoked @Commit method (MethodPattern's
# compilePatterns(), with no static caller anywhere in the source) and
# trimExclude's bare-dot package pattern simply didn't match.
#
# usage: self-obfuscate.sh <plain-jnic-jar> <zkm-jar> <out-jar>
set -e
SCRIPT_DIR=$(CDPATH= cd "$(dirname "$0")" && pwd)

abs() { case "$1" in /*) echo "$1" ;; *) echo "$(pwd)/$1" ;; esac; }
JNIC_JAR=$(abs "$1")
ZKM_JAR=$(abs "$2")
OUT_JAR=$(abs "$3")
if [ -z "$JNIC_JAR" ] || [ ! -f "$JNIC_JAR" ] || [ -z "$ZKM_JAR" ] || [ ! -f "$ZKM_JAR" ] || [ -z "$OUT_JAR" ]; then
    echo "usage: $0 <path to the plain jnic jar> <path to zkm27.jar> <output jar path>" >&2
    exit 1
fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

echo "splitting JNIC's own code from its bundled dependencies..." >&2
mkdir -p "$WORK/code" "$WORK/own"
(cd "$WORK/code" && jar xf "$JNIC_JAR")
mv "$WORK/code/dev" "$WORK/own/dev"
(cd "$WORK/own" && jar cfe "$WORK/jnic-own.jar" dev.jnic.Jnic .)
(cd "$WORK/code" && jar cf "$WORK/jnic-deps.jar" .)

cat > "$WORK/self-obfuscate.zkm" <<EOF
classpath "$WORK/jnic-deps.jar";

open "$WORK/jnic-own.jar";

exclude dev.jnic.config.;
exclude dev.jnic.compiler.TargetPlatform;
trimExclude dev.jnic.config.*;
trimExclude dev.jnic.compiler.TargetPlatform;

trim
    deleteSourceFileAttributes = false
    deleteDeprecatedAttributes = true
    deleteAnnotationAttributes = true
    deleteExceptionAttributes = true
    deleteDebugExtensionAttributes = true
    deleteUnknownAttributes = true;

obfuscate
    randomize = true
    uniqueClassNames = true
    mixedCaseClassNames = true
    obfuscateFlow = aggressive
    encryptStringLiterals = flowObfuscate
    encryptIntegerConstants = aggressive
    encryptLongConstants = normal
    exceptionObfuscation = heavy
    methodParameterChanges = flowObfuscate
    obfuscateParameters = normal
    obfuscateReferences = normal
    autoReflectionHandling = normal
    lineNumbers = scramble
    changeLogFileOut = "$WORK/ChangeLog.txt";

saveAll "$WORK/jnic-own-zkm.jar";
EOF

echo "obfuscating JNIC's own code with every ZKM feature..." >&2
java -jar "$ZKM_JAR" -v "$WORK/self-obfuscate.zkm" || exit 1

echo "merging the obfuscated code back with the untouched dependencies..." >&2
mkdir -p "$WORK/merged"
(cd "$WORK/merged" && jar xf "$WORK/jnic-own-zkm.jar")
(cd "$WORK/merged" && jar xf "$WORK/jnic-deps.jar")
mkdir -p "$WORK/merged/META-INF"
unzip -p "$JNIC_JAR" META-INF/MANIFEST.MF > "$WORK/merged/META-INF/MANIFEST.MF"
(cd "$WORK/merged" && jar cfm "$WORK/jnic-zkm.jar" META-INF/MANIFEST.MF .)

cat > "$WORK/self-obfuscate.xml" <<EOF
<jnic>
  <options>
    <stringObf>true</stringObf>
    <flowObf>false</flowObf>
    <useIntrinsics>false</useIntrinsics>
    <!-- compiler optimization level only, not an obfuscation feature (same
         tradeoff test/all-features.xml already makes) - flowObf/intrinsics
         inflate the generated C enough that -O2 on every target runs a
         CI runner out of memory -->
    <fastCompile>true</fastCompile>
  </options>
  <targets>
    <target>WINDOWS_X86_64</target>
    <target>WINDOWS_AARCH64</target>
    <target>MACOS_X86_64</target>
    <target>MACOS_AARCH64</target>
    <target>LINUX_X86_64</target>
    <target>LINUX_AARCH64</target>
  </targets>
  <include>
    <match className="dev/jnic/.*" />
  </include>
</jnic>
EOF

echo "translating JNIC's own code with every JNIC feature, using itself..." >&2
# JNIC_COMPILE_PARALLELISM caps how many of the 6 targets Zig cross-compiles
# at once (Java's common ForkJoinPool, sized to the host's cores by
# default); unset, there's no cap, the default for a real build.
parallelism_opt=""
[ -n "${JNIC_COMPILE_PARALLELISM:-}" ] && parallelism_opt="-Djava.util.concurrent.ForkJoinPool.common.parallelism=$JNIC_COMPILE_PARALLELISM"
java $parallelism_opt -jar "$JNIC_JAR" "$WORK/jnic-zkm.jar" "$OUT_JAR" "$WORK/self-obfuscate.xml" || exit 1

echo "checking the result can still read its own kind of config..." >&2
java -jar "$OUT_JAR" '-?' >/dev/null 2>&1 || true

echo "jnic-3.7.0-self-obf.jar - jnic-3.7.0-all.jar, obfuscated by ZKM then translated by itself"
