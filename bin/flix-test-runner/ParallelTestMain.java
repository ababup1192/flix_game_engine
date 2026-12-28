// flix.jar の TestRunner の代わりに、この jar の TestRunner を読み込ませてから flix を起こす。
// WhyNot: この jar を flix.jar より前に置かない — クラスパスの頭が変わると AOT キャッシュが使えず、コンパイルが約 2 秒遅くなる。
import ca.uwaterloo.flix.tools.Tester;
import java.io.InputStream;
import java.lang.invoke.MethodHandles;
import java.net.URI;
import java.util.jar.JarFile;

public class ParallelTestMain {
    public static void main(String[] args) throws Exception {
        URI self = ParallelTestMain.class.getProtectionDomain().getCodeSource().getLocation().toURI();
        try (JarFile jar = new JarFile(new java.io.File(self));
             InputStream in = jar.getInputStream(jar.getEntry("ca/uwaterloo/flix/tools/Tester$TestRunner.class"))) {
            MethodHandles.privateLookupIn(Tester.class, MethodHandles.lookup()).defineClass(in.readAllBytes());
        } catch (LinkageError e) {
            System.out.println("[flix] テストを 1 件ずつ流す（TestRunner を差し替えられない: " + e + "）");
        }
        ca.uwaterloo.flix.Main.main(args);
    }
}
