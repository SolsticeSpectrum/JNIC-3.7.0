// Compiled against the original commons-lang3 jar, run against the
// obfuscated one. This only works because the regression script's ZKM
// script keeps commons-lang3's public API names and method signatures
// stable (see regression-commons-lang.sh) - everything each of these calls
// runs through underneath (string handling, flow, exceptions, enums,
// builder/tuple override hierarchies, numeric constants) is still fully
// obfuscated with every feature. A wrong result or an unexpected Error
// (AbstractMethodError, NoSuchMethodError, VerifyError, ...) here means the
// obfuscated internals are wrong, not just unreachable.
import org.apache.commons.lang3.ArrayUtils;
import org.apache.commons.lang3.EnumUtils;
import org.apache.commons.lang3.ObjectUtils;
import org.apache.commons.lang3.StringUtils;
import org.apache.commons.lang3.Validate;
import org.apache.commons.lang3.builder.EqualsBuilder;
import org.apache.commons.lang3.builder.HashCodeBuilder;
import org.apache.commons.lang3.builder.ToStringBuilder;
import org.apache.commons.lang3.exception.ExceptionUtils;
import org.apache.commons.lang3.math.NumberUtils;
import org.apache.commons.lang3.time.DurationFormatUtils;
import org.apache.commons.lang3.tuple.ImmutablePair;
import org.apache.commons.lang3.tuple.ImmutableTriple;
import org.apache.commons.lang3.tuple.Pair;
import org.apache.commons.lang3.tuple.Triple;

import java.util.List;
import java.util.Set;

public class CommonsLangSmoke {
    static int checks = 0;

    static void check(boolean cond, String what) {
        checks++;
        if (!cond) {
            throw new AssertionError("FAILED: " + what);
        }
    }

    enum Direction { NORTH, SOUTH, EAST, WEST }

    public static void main(String[] args) {
        // StringUtils - plain string handling
        check(StringUtils.isBlank("   "), "StringUtils.isBlank");
        check(!StringUtils.isBlank("x"), "StringUtils.isBlank negative");
        check("cba".equals(StringUtils.reverse("abc")), "StringUtils.reverse");
        check("Abc".equals(StringUtils.capitalize("abc")), "StringUtils.capitalize");
        check("a,b,c".equals(StringUtils.join(new String[]{"a", "b", "c"}, ",")), "StringUtils.join");
        check("abc".equals(StringUtils.trim("  abc  ")), "StringUtils.trim");

        // ArrayUtils
        int[] arr = {1, 2, 3};
        ArrayUtils.reverse(arr);
        check(arr[0] == 3 && arr[1] == 2 && arr[2] == 1, "ArrayUtils.reverse");
        check(ArrayUtils.contains(new int[]{5, 6, 7}, 6), "ArrayUtils.contains");
        check(ArrayUtils.isEmpty(new int[0]), "ArrayUtils.isEmpty");

        // NumberUtils - numeric parsing/constants
        check(NumberUtils.toInt("42") == 42, "NumberUtils.toInt");
        check(NumberUtils.toInt("not-a-number", -1) == -1, "NumberUtils.toInt default");
        check(NumberUtils.max(1, 5, 3) == 5, "NumberUtils.max");
        check(NumberUtils.isDigits("12345"), "NumberUtils.isDigits");

        // ObjectUtils
        check("fallback".equals(ObjectUtils.defaultIfNull(null, "fallback")), "ObjectUtils.defaultIfNull");
        check(ObjectUtils.allNotNull("a", "b"), "ObjectUtils.allNotNull");

        // Validate - exercises the thrown-exception path (interacts with
        // exceptionObfuscation on the method that throws)
        boolean threw = false;
        try {
            Validate.isTrue(false, "expected failure");
        } catch (IllegalArgumentException e) {
            threw = true;
            check("expected failure".equals(e.getMessage()), "Validate.isTrue message");
        }
        check(threw, "Validate.isTrue did not throw");

        // ExceptionUtils - exception chain walking
        Exception root = new IllegalStateException("root cause");
        Exception wrapped = new RuntimeException("wrapper", root);
        check(ExceptionUtils.getRootCause(wrapped) == root, "ExceptionUtils.getRootCause");

        // builder.* - override-heavy classes (equals/hashCode/toString),
        // exactly the shape of the override-group bug this project fixed
        String s1 = new ToStringBuilder("x").append("n", 1).toString();
        check(s1 != null && s1.contains("1"), "ToStringBuilder");
        check(new EqualsBuilder().append(1, 1).isEquals(), "EqualsBuilder");
        check(new HashCodeBuilder().append(1).toHashCode() == new HashCodeBuilder().append(1).toHashCode(), "HashCodeBuilder");

        // tuple.* - generic override-heavy value classes
        Pair<String, Integer> pair = ImmutablePair.of("a", 1);
        check("a".equals(pair.getLeft()) && pair.getRight() == 1, "Pair.of");
        Triple<String, Integer, Boolean> triple = ImmutableTriple.of("a", 1, true);
        check("a".equals(triple.getLeft()) && triple.getMiddle() == 1 && triple.getRight(), "Triple.of");
        check(pair.equals(ImmutablePair.of("a", 1)), "Pair.equals");

        // EnumUtils - enum constant handling and synthetic $VALUES machinery
        List<Direction> dirs = EnumUtils.getEnumList(Direction.class);
        check(dirs.size() == 4, "EnumUtils.getEnumList size");
        check(dirs.contains(Direction.NORTH), "EnumUtils.getEnumList contains");
        Set<Direction> bitSet = EnumUtils.processBitVector(Direction.class, 0b0101L);
        check(bitSet.contains(Direction.NORTH) && bitSet.contains(Direction.EAST), "EnumUtils.processBitVector");
        check(!bitSet.contains(Direction.SOUTH), "EnumUtils.processBitVector exclusion");

        // time.DurationFormatUtils - more string/numeric formatting logic
        String duration = DurationFormatUtils.formatDurationWords(90061000L, true, true);
        check(duration != null && duration.length() > 0, "DurationFormatUtils.formatDurationWords");

        System.out.println("SMOKE-OK (" + checks + " checks)");
    }
}
