// Same idea as CommonsLangSmoke.java: compiled against the original guava
// jar, run against the obfuscated one, kept callable only because
// regression-guava.sh excludes com.google.common's public API (names and
// signatures) while every internal is fully obfuscated.
import com.google.common.base.Optional;
import com.google.common.base.Splitter;
import com.google.common.cache.Cache;
import com.google.common.cache.CacheBuilder;
import com.google.common.collect.ImmutableList;
import com.google.common.collect.ImmutableMap;
import com.google.common.collect.Lists;
import com.google.common.collect.Maps;
import com.google.common.collect.Multimap;
import com.google.common.collect.ArrayListMultimap;
import com.google.common.graph.MutableGraph;
import com.google.common.graph.GraphBuilder;
import com.google.common.hash.HashCode;
import com.google.common.hash.Hashing;
import com.google.common.primitives.Ints;

import java.util.List;
import java.util.Map;

public class GuavaSmoke {
    static int checks = 0;

    static void check(boolean cond, String what) {
        checks++;
        if (!cond) {
            throw new AssertionError("FAILED: " + what);
        }
    }

    public static void main(String[] args) {
        // base - Optional, Splitter
        Optional<String> opt = Optional.of("x");
        check(opt.isPresent() && "x".equals(opt.get()), "Optional.of");
        List<String> parts = Splitter.on(',').splitToList("a,b,c");
        check(parts.size() == 3 && "b".equals(parts.get(1)), "Splitter.splitToList");

        // collect - ImmutableList/ImmutableMap, Multimap, override-heavy value types
        ImmutableList<Integer> list = ImmutableList.of(1, 2, 3);
        check(list.size() == 3 && list.get(2) == 3, "ImmutableList.of");
        ImmutableMap<String, Integer> map = ImmutableMap.of("a", 1, "b", 2);
        check(map.get("a") == 1 && map.get("b") == 2, "ImmutableMap.of");
        Multimap<String, Integer> multimap = ArrayListMultimap.create();
        multimap.put("k", 1);
        multimap.put("k", 2);
        check(multimap.get("k").size() == 2, "ArrayListMultimap");
        List<Integer> reversed = Lists.reverse(list);
        check(reversed.get(0) == 3 && reversed.get(2) == 1, "Lists.reverse");
        Map<String, String> transformed = Maps.transformValues(map, v -> "v" + v);
        check("v1".equals(transformed.get("a")), "Maps.transformValues");

        // cache - builder pattern, override-heavy internals
        Cache<String, String> cache = CacheBuilder.newBuilder().maximumSize(10).build();
        cache.put("k", "v");
        check("v".equals(cache.getIfPresent("k")), "CacheBuilder/Cache");

        // graph - a more structurally demanding module (generics, mutable graph internals)
        MutableGraph<String> graph = GraphBuilder.directed().build();
        graph.putEdge("a", "b");
        check(graph.hasEdgeConnecting("a", "b"), "MutableGraph.putEdge");
        check(graph.successors("a").contains("b"), "MutableGraph.successors");

        // hash - numeric/bit-level logic
        HashCode hc = Hashing.sha256().hashString("hello", java.nio.charset.StandardCharsets.UTF_8);
        check(hc.toString().equals("2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"), "Hashing.sha256");

        // primitives
        check(Ints.max(3, 1, 4, 1, 5) == 5, "Ints.max");

        System.out.println("SMOKE-OK (" + checks + " checks)");
    }
}
