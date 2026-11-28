HAnim X3D controller generator (SaxonJ-HE 12.10)
=================================================

Files
-----
HAnimJointControllerGenerator.xsl  XSLT 3.0 validator and generator
TransformHAnim.java                Java s9api wrapper for SaxonJ-HE 12.10
HAnimJointPickDispatcher.js        External Script implementation referenced by output

Build
-----
Place Saxon-HE-12.10.jar beside TransformHAnim.java, then:

  javac -cp Saxon-HE-12.10.jar TransformHAnim.java

Run (Linux/macOS):

  java -cp Saxon-HE-12.10.jar:. TransformHAnim input.x3d output.x3d

Run (Windows):

  java -cp Saxon-HE-12.10.jar;. TransformHAnim input.x3d output.x3d

Optional stylesheet argument:

  java -cp Saxon-HE-12.10.jar:. TransformHAnim input.x3d output.x3d HAnimJointControllerGenerator.xsl

The wrapper uses Saxon s9api: Processor -> XsltCompiler -> XsltExecutable ->
XsltTransformer -> Serializer. Saxon-HE is sufficient; no Saxon-EE features
are used.

What the stylesheet does
------------------------
* Requires exactly one HAnimHumanoid definition.
* Finds HAnimJoint definitions (not USE instances) in document/depth-first order.
* Rejects missing, duplicate, empty, or non-conservative joint names.
* Uses a conservative name policy: [A-Za-z_][A-Za-z0-9_.-]{0,127}.
  This rejects decoded quote characters, ampersands, whitespace, XML-escaped
  punctuation such as a literal quote represented by &quot;, and other unsafe
  characters. XML entity decoding happens before validation.
* Injects one deterministic TouchSensor into each HAnimSegment associated with
  a joint, using generated names hanimGen_ts_0001, etc.
* Emits BooleanTrigger -> IntegerTrigger -> one common Script input route per joint.
* Supplies jointNames, parentIndex, firstChildIndex, previousSiblingIndex, and
  nextSiblingIndex to one external Script node.

Important integration boundary
------------------------------
This is a validated, generated picking/traversal scaffold, not yet a complete
replacement for HAnimGimbalJointController18.x3d. The source humanoid's original
geometry and hierarchy are preserved, and TouchSensors are inserted into
segments. The external dispatcher currently validates and reports selection;
it intentionally does not reproduce the original gimbal, material highlighting,
rotation limits, export/import, or UI logic. Those behaviors need to be migrated
from the existing controller and connected to set_pickIndex(index).

The generated event network assumes the source HAnimHumanoid is in a normal X3D
Scene and that its segments can contain TouchSensor children. The generated
TouchSensor detects geometry in its segment; a segment with no pickable geometry
will not become pickable merely by adding a sensor.

Name validation applies to HAnimJoint @name, not to XML's NMTOKEN type alone.
HAnimJoint@name is an SFString. Generated DEF names are based only on numeric
indices and therefore never interpolate untrusted joint names.
