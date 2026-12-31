// Smoke test for self-obfuscation's run-demo.sh: a self-obfuscated zkm27.jar must be
// able to correctly obfuscateFlow this exact program (chained boolean assignment is
// the shape that exposed both bugs fixed here - see the top-level README's
// "self-obfuscation" section). run-demo.sh retries self-obfuscation with a fresh
// random outcome if this fails, rather than shipping a jar that can't be trusted.
import java.util.ArrayList;

public class Smoke {
    ArrayList<int[]> positions = new ArrayList<>();
    int hits;

    public static void main(String[] args) {
        Smoke s = new Smoke();
        s.positions.add(new int[]{1, 2});
        s.positions.add(new int[]{1, 2});
        s.positions.add(new int[]{3, 4});
        s.check();
        System.out.println("hits=" + s.hits);
    }

    void check() {
        int[] crit = positions.get(positions.size() - 1);
        int i = 0;
        while (i <= positions.size() - 2) {
            boolean bite;
            boolean bl = bite = crit[0] == positions.get(i)[0] && crit[1] == positions.get(i)[1];
            if (bite) {
                hits++;
            }
            ++i;
        }
    }
}
