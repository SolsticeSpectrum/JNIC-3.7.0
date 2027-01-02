# Shared helpers for the regression gates.
#
# The gates take two arguments: a JNIC jar, and optionally a ZKM jar. With only
# the JNIC jar the target is translated by JNIC alone. With the ZKM jar as the
# second argument the target is first obfuscated by ZKM and the result is then
# translated by JNIC.

case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) CP_SEP=';' ;;
    *) CP_SEP=':' ;;
esac

# jnic_obfuscate <jnic-jar> <config> <in-jar> <out-jar> <work-dir>
# Translates one jar with every JNIC feature on. Fails if JNIC errors out or
# produces no output.
#
# The translation cross-compiles native code for every target platform via
# Zig regardless of the host OS, so its result is the same on every host -
# only running it to verify differs by OS/arch. Set JNIC_USE_TRANSLATED to
# an already-translated jar to skip the translation (and the Zig dependency)
# and just use that jar; set JNIC_SAVE_TRANSLATED to a path to additionally
# copy the translated jar there (for a later, different-OS run to pick up
# via JNIC_USE_TRANSLATED). Set JNIC_COMPILE_PARALLELISM to cap how many of
# the (up to 6) targets JNIC cross-compiles with Zig at once - it uses Java's
# common ForkJoinPool for that, sized to the host's cores by default, which
# a small, shared CI runner can't back for a real library; unset, there's no
# cap (every target compiles at once, the default for a real build).
jnic_obfuscate() {
    jnic_jar="$1"
    config="$2"
    in_jar="$3"
    out_jar="$4"
    work="$5"

    if [ -n "${JNIC_USE_TRANSLATED:-}" ]; then
        cp "$JNIC_USE_TRANSLATED" "$out_jar"
    else
        parallelism_opt=""
        [ -n "${JNIC_COMPILE_PARALLELISM:-}" ] && parallelism_opt="-Djava.util.concurrent.ForkJoinPool.common.parallelism=$JNIC_COMPILE_PARALLELISM"
        # Streamed straight to this step's own log (via tee), not only buffered to a
        # file: if the process/runner dies mid-translation, whatever already printed
        # survives in the CI log even though the file on the dying runner's disk is
        # lost with it. The actual pass/fail signal is the output file existing below,
        # not this pipeline's exit status (piping through tee loses that).
        java $parallelism_opt -jar "$jnic_jar" "$in_jar" "$out_jar" "$config" 2>&1 | tee "$work/jnic.log"
        [ -f "$out_jar" ] || { echo "no translated jar produced" >&2; tail -40 "$work/jnic.log" >&2; return 1; }
    fi

    if [ -n "${JNIC_SAVE_TRANSLATED:-}" ]; then
        mkdir -p "$(dirname "$JNIC_SAVE_TRANSLATED")"
        cp "$out_jar" "$JNIC_SAVE_TRANSLATED"
    fi
}

# zkm_obfuscate_library_kept_api <zkm-jar> <target-jar> <package-prefix> <out-jar> <changelog> <work-dir> [extra-classpath-jar]
# Obfuscates a jar with every ZKM feature on, while keeping one package tree's
# public API (names and method signatures) stable so a smoke test written
# against the original jar can still call into the result.
# extra-classpath-jar is for a dependency the target jar needs resolvable but
# that isn't itself part of what's being obfuscated (e.g. Guava's separate
# failureaccess jar). A single colon-joined classpath string: a second
# classpath statement replaces the first rather than adding to it, and it has
# to come before the open statement.
zkm_obfuscate_library_kept_api() {
    zkm_jar="$1"
    target_jar="$2"
    package_prefix="$3"
    out_jar="$4"
    changelog="$5"
    work="$6"
    extra_classpath="$7"

    package_list=$(jar tf "$target_jar" | grep -oE "${package_prefix}[a-zA-Z0-9_/]*/" | sort -u | sed 's#/$##; s#/#.#g')
    package_exclude=$(echo "$package_list" | awk '{printf "%s%s.", (NR>1 ? " and\n" : ""), $0}')
    class_pattern=$(echo "$package_prefix" | sed 's#/#.#g')

    classpath_stmt=""
    [ -n "$extra_classpath" ] && classpath_stmt="classpath \"$extra_classpath\";"

    cat > "$work/obfuscate.zkm" <<EOF
$classpath_stmt
open "$target_jar";

exclude $package_exclude;
exclude public ${class_pattern}*.*;
exclude public ${class_pattern}*.* public *(*);
methodParameterChangesExclude public ${class_pattern}*.* public *(*);

obfuscate
    obfuscateFlow = aggressive
    encryptStringLiterals = flowObfuscate
    encryptIntegerConstants = aggressive
    encryptLongConstants = normal
    exceptionObfuscation = heavy
    methodParameterChanges = flowObfuscate
    autoReflectionHandling = normal
    changeLogFileOut = "$changelog";

saveAll "$out_jar";
EOF

    (cd "$work" && java -jar "$zkm_jar" -v "$work/obfuscate.zkm") > "$work/obfuscate.log" 2>&1 || {
        echo "obfuscation failed:" >&2
        tail -40 "$work/obfuscate.log" >&2
        return 1
    }
    [ -f "$out_jar" ] || { echo "no obfuscated jar produced" >&2; tail -40 "$work/obfuscate.log" >&2; return 1; }
}

# zkm_obfuscate_standalone <zkm-jar> <target-jar> <out-jar> <work-dir>
# Obfuscates a standalone program jar with every ZKM feature on, keeping the
# packages whose tests look up their own classes, resources and member counts
# by literal name/shape.
zkm_obfuscate_standalone() {
    zkm_jar="$1"
    target_jar="$2"
    out_jar="$3"
    work="$4"

    package_exclude=$(jar tf "$target_jar" | grep -oE 'pack/tests/reflects[a-zA-Z0-9_/]*/' | sort -u | sed 's#/$##; s#/#.#g' | awk '{printf "%s%s.", (NR>1 ? " and\n" : ""), $0}')

    cat > "$work/obfuscate.zkm" <<EOF
open "$target_jar";

exclude $package_exclude;
exclude pack.tests.reflects*.*;
exclude pack.tests.reflects*.* *(*) and pack.tests.reflects*.* *;
methodParameterChangesExclude pack.tests.reflects*.* *(*);
obfuscateFlowExclude pack.tests.reflects*.*;
integerEncryptionExclude pack.tests.reflects*.*;
longEncryptionExclude pack.tests.reflects*.*;
stringEncryptionExclude pack.tests.reflects*.*;
obfuscateExceptionsExclude pack.tests.reflects*.*;

obfuscate
    obfuscateFlow = aggressive
    encryptStringLiterals = flowObfuscate
    encryptIntegerConstants = aggressive
    encryptLongConstants = normal
    exceptionObfuscation = heavy
    methodParameterChanges = flowObfuscate
    autoReflectionHandling = normal
    changeLogFileOut = "$work/ChangeLog.txt";

saveAll "$out_jar";
EOF

    (cd "$work" && java -jar "$zkm_jar" -v "$work/obfuscate.zkm") > "$work/obfuscate.log" 2>&1 || {
        echo "obfuscation failed:" >&2
        tail -40 "$work/obfuscate.log" >&2
        return 1
    }
    [ -f "$out_jar" ] || { echo "no obfuscated jar produced" >&2; tail -40 "$work/obfuscate.log" >&2; return 1; }
}
