import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;

import net.sf.saxon.s9api.Processor;
import net.sf.saxon.s9api.QName;
import net.sf.saxon.s9api.Serializer;
import net.sf.saxon.s9api.XdmAtomicValue;
import net.sf.saxon.s9api.SaxonApiException;
import net.sf.saxon.s9api.XsltCompiler;
import net.sf.saxon.s9api.XsltExecutable;
import net.sf.saxon.s9api.XsltTransformer;
import javax.xml.transform.stream.StreamSource;

/**
 * Builds a humanoid-specific HAnim gimbal controller document.
 *
 * Usage:
 *   java -cp "Saxon-HE-12.10.jar;xmlresolver-5.x.jar;." TransformHAnim \
 *        humanoid.x3d output.x3d [HAnimGimbalJointController18.x3d] \
 *        [HAnimGimbalControllerMigration.xsl]
 *
 * The output .x3d references a sibling external JavaScript file.  No
 * ECMAScript source is embedded in the generated XML.
 */
public final class TransformHAnim {
    private TransformHAnim() {}

    public static void main(String[] args) {
        if (args.length < 2 || args.length > 4) {
            usage();
            System.exit(2);
        }

        try {
            Path humanoid = Paths.get(args[0]).toAbsolutePath().normalize();
            Path output = Paths.get(args[1]).toAbsolutePath().normalize();
            Path template = args.length >= 3
                    ? Paths.get(args[2]).toAbsolutePath().normalize()
                    : Paths.get("HAnimGimbalJointController18.x3d").toAbsolutePath().normalize();
            Path stylesheet = args.length >= 4
                    ? Paths.get(args[3]).toAbsolutePath().normalize()
                    : Paths.get("HAnimGimbalControllerMigration.xsl").toAbsolutePath().normalize();

            requireFile(humanoid, "Humanoid input");
            requireFile(template, "Controller template");
            requireFile(stylesheet, "XSLT stylesheet");
            if (humanoid.equals(output)) {
                throw new IllegalArgumentException("Output must not overwrite the input humanoid.");
            }
            if (template.equals(output) || stylesheet.equals(output)) {
                throw new IllegalArgumentException("Output must not overwrite the controller template or stylesheet.");
            }

            Path outputParent = output.getParent();
            if (outputParent != null) Files.createDirectories(outputParent);

            String outputName = output.getFileName().toString();
            int dot = outputName.lastIndexOf('.');
            String scriptName = (dot > 0 ? outputName.substring(0, dot) : outputName)
                    + ".js";
            Path scriptOutput = output.resolveSibling(scriptName);

            Processor processor = new Processor(false); // Saxon-HE
            XsltCompiler compiler = processor.newXsltCompiler();
            compiler.setXsltLanguageVersion("3.0");
            XsltExecutable executable = compiler.compile(new StreamSource(stylesheet.toFile()));
            XsltTransformer transformer = executable.load();

            StreamSource source = new StreamSource(humanoid.toFile());
            source.setSystemId(humanoid.toUri().toString());
            transformer.setSource(source);
            transformer.setParameter(new QName("controller-template-uri"),
                    new XdmAtomicValue(template.toUri().toString()));
            transformer.setParameter(new QName("script-output-uri"),
                    new XdmAtomicValue(scriptOutput.toUri().toString()));
            transformer.setParameter(new QName("script-url"),
                    new XdmAtomicValue(scriptName));

            Serializer serializer = processor.newSerializer(output.toFile());
            serializer.setOutputProperty(Serializer.Property.METHOD, "xml");
            serializer.setOutputProperty(Serializer.Property.ENCODING, "UTF-8");
            serializer.setOutputProperty(Serializer.Property.INDENT, "yes");
            transformer.setDestination(serializer);
            transformer.transform();

            System.out.println("Generated controller: " + output);
            System.out.println("External controller script: " + scriptOutput);
            System.out.println("Humanoid source: " + humanoid);
            System.out.println("Controller template: " + template);
        } catch (SaxonApiException e) {
            System.err.println("Saxon transformation failed: " + e.getMessage());
            System.exit(1);
        } catch (Exception e) {
            System.err.println("HAnim controller generation failed: " + e.getMessage());
            e.printStackTrace(System.err);
            System.exit(1);
        }
    }

    private static void requireFile(Path path, String description) {
        if (!Files.isRegularFile(path) || !Files.isReadable(path)) {
            throw new IllegalArgumentException(description + " is not a readable file: " + path);
        }
    }

    private static void usage() {
        System.err.println("Usage: java TransformHAnim <humanoid.x3d> <output.x3d> "
                + "[controller-template.x3d] [migration-stylesheet.xsl]");
    }
}
