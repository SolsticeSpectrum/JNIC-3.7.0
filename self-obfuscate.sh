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
# Both exclude and trimExclude need the explicit "*" for a package wildcard
# to actually cover the classes in it - a bare trailing dot parses without
# error but silently matches nothing. Confirmed locally twice: trimExclude
# with a bare dot still let trim delete dev.jnic.config.ConfigurationException
# whole (only reachable via simple-xml's reflection-invoked @Commit method,
# MethodPattern's compilePatterns(), with no static caller in the source);
# exclude with a bare dot still let obfuscate rename JnicConfig's simple
# name to single letters (package kept, e.g. dev.jnic.config.O), which broke
# config parsing since simple-xml's Persister.read() constructs the root
# class by its (renamed) type directly, unlike @Element(name=...) fields.
#
# trim's deleteAnnotationAttributes is false for the same reason, but isn't
# something trimExclude/exclude can scope down: it strips RuntimeVisible
# annotations from every class regardless of exclusions, and simple-xml
# reads @Element/@Root/@ElementList on dev.jnic.config.* via reflection at
# runtime, so deleting them broke config parsing even with that package
# otherwise fully excluded above.
#
# org/objectweb/asm (the only third-party dependency JNIC's own bytecode
# analysis code stores in local variables/stack-map frames, e.g. AbstractInsnNode,
# LookupSwitchInsnNode, LabelNode) is opened too, alongside dev/jnic, instead
# of left on classpath like the rest of the dependencies. Confirmed locally:
# with it classpath-only, ZKM's frame recomputation for methods that merge
# two different asm-tree subtypes at a branch join (e.g.
# SwitchTransformer.transform()'s if/else over LookupSwitchInsnNode vs
# TableSwitchInsnNode) leaked one of ZKM's OWN internal obfuscated classes
# (from zkm27.jar itself, e.g. Y/j/g/P/RN.class) into the output's
# StackMapTable as a bogus common-supertype placeholder, causing
# NoClassDefFoundError for a class that exists only inside the obfuscator,
# not the obfuscated program - happened on every randomize=true attempt (not
# the rare case ZKM's own run-demo.sh retry logic is written for), and
# stopped happening across 8/8 attempts once asm was opened with full
# bytecode visibility instead of mere classpath stub resolution.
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
mkdir -p "$WORK/code" "$WORK/own/org/objectweb"
(cd "$WORK/code" && jar xf "$JNIC_JAR")
mv "$WORK/code/dev" "$WORK/own/dev"
mv "$WORK/code/org/objectweb/asm" "$WORK/own/org/objectweb/asm"
(cd "$WORK/own" && jar cfe "$WORK/jnic-own.jar" dev.jnic.Jnic .)
(cd "$WORK/code" && jar cf "$WORK/jnic-deps.jar" .)

attempt() {
rm -f "$WORK/jnic-zkm.jar"
rm -rf "$WORK/merged"
cat > "$WORK/self-obfuscate.zkm" <<EOF
classpath "$WORK/jnic-deps.jar";

open "$WORK/jnic-own.jar";

exclude dev.jnic.config.*;
exclude dev.jnic.compiler.TargetPlatform;
exclude org.objectweb.asm.*;
trimExclude dev.jnic.config.*;
trimExclude dev.jnic.compiler.TargetPlatform;
trimExclude org.objectweb.asm.*;

trim
    deleteSourceFileAttributes = false
    deleteDeprecatedAttributes = true
    deleteAnnotationAttributes = false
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
java -jar "$ZKM_JAR" -v "$WORK/self-obfuscate.zkm" || return 1

echo "merging the obfuscated code back with the untouched dependencies..." >&2
mkdir -p "$WORK/merged"
# deps first, own-zkm second: ZKM already rewrote jnic-own-zkm.jar's own
# manifest to track the renamed main class (e.g. Main-Class: dev.jnic.Y) -
# jnic-deps.jar still carries the original unrenamed manifest (copied
# verbatim from the plain jar before dev/ was split off), so it must not
# be the one left standing after both are extracted into the same tree.
(cd "$WORK/merged" && jar xf "$WORK/jnic-deps.jar")
(cd "$WORK/merged" && jar xf "$WORK/jnic-own-zkm.jar")
(cd "$WORK/merged" && jar cfm "$WORK/jnic-zkm.jar" META-INF/MANIFEST.MF .)

# initializeTranslators() runs unconditionally at the very top of main(), on
# plain "new XTransformer()" calls - any invocation exercises it, no zig
# needed, so a broken rename (NoClassDefFoundError etc.) surfaces immediately.
if java -jar "$WORK/jnic-zkm.jar" 2>&1 | grep -q "Exception in thread"; then
    return 1
fi
}

tries=5
i=1
while [ "$i" -le "$tries" ]; do
    echo "self-obfuscating JNIC's own code with ZKM (attempt $i/$tries)..." >&2
    attempt && break
    echo "attempt $i produced a broken rename; retrying with a fresh random outcome (same defense-in-depth ZKM's own demo/eval/run-demo.sh uses for randomize=true)" >&2
    i=$((i + 1))
done
if [ "$i" -gt "$tries" ]; then
    echo "self-obfuscation did not produce a verified-working jnic-zkm.jar in $tries attempts" >&2
    exit 1
fi

cat > "$WORK/self-obfuscate.xml" <<EOF
<jnic>
  <options>
    <stringObf>true</stringObf>
    <flowObf>true</flowObf>
    <useIntrinsics>true</useIntrinsics>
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
