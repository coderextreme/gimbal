<?xml version="1.0" encoding="UTF-8"?>
<xsl:stylesheet version="3.0"
  xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
  xmlns:xs="http://www.w3.org/2001/XMLSchema"
  xmlns:f="urn:hanim-controller-generator"
  exclude-result-prefixes="xs f">

  <xsl:output method="xml" encoding="UTF-8" indent="yes" doctype-system="https://www.web3d.org/specifications/x3d-4.0.dtd" doctype-public="ISO//Web3D//DTD X3D 4.0//EN"/>
  <xsl:mode on-no-match="shallow-copy"/>

  <xsl:param name="strictNames" as="xs:boolean" select="true()"/>
  <xsl:param name="injectPickSensors" as="xs:boolean" select="true()"/>
  <xsl:param name="dispatcherUrl" as="xs:string" select="'HAnimJointPickDispatcher.js'"/>
  <xsl:param name="controllerDEF" as="xs:string" select="'hanimGen_jointPickDispatcher'"/>

  <xsl:function name="f:joint-name" as="xs:string">
    <xsl:param name="j" as="element()"/>
    <xsl:sequence select="normalize-space(string($j/@name))"/>
  </xsl:function>

  <xsl:function name="f:safe" as="xs:boolean">
    <xsl:param name="s" as="xs:string"/>
    <!-- Conservative application identifier policy. NMTOKEN alone is too permissive. -->
    <xsl:sequence select="string-length($s) gt 0 and string-length($s) le 128
      and matches($s, '^[A-Za-z_][A-Za-z0-9_.-]*$')
      and not(contains($s, '&amp;'))"/>
  </xsl:function>

  <xsl:template match="/">
    <xsl:variable name="humanoids" select="//*[local-name()='HAnimHumanoid'][not(@USE)]"/>
    <xsl:if test="count($humanoids) ne 1">
      <xsl:message terminate="yes">Expected exactly one HAnimHumanoid definition; found <xsl:value-of select="count($humanoids)"/>.</xsl:message>
    </xsl:if>
    <xsl:variable name="humanoid" select="$humanoids[1]"/>
    <xsl:variable name="joints" select="$humanoid//*[local-name()='HAnimJoint'][not(@USE)]"/>
    <xsl:if test="empty($joints)">
      <xsl:message terminate="yes">The HAnimHumanoid contains no HAnimJoint definitions.</xsl:message>
    </xsl:if>
    <xsl:variable name="bad" select="$joints[not(f:safe(f:joint-name(.)))]"/>
      <xsl:if test="$strictNames and exists($bad)">
      <xsl:message terminate="yes">Invalid HAnimJoint name(s): <xsl:value-of select="string-join(for $j in $bad return concat('[', string($j/@name), ']'), ', ')"/>. Allowed: [A-Za-z_][A-Za-z0-9_.-]{0,127}.</xsl:message>
    </xsl:if>
    <xsl:if test="$strictNames and (some $n in $joints/@name/string() satisfies count($joints[@name = $n]) gt 1)">
      <xsl:message terminate="yes">Duplicate HAnimJoint @name values are not allowed.</xsl:message>
    </xsl:if>
    <xsl:if test="exists($joints[not(@name)])">
      <xsl:message terminate="yes">Every HAnimJoint definition must have a non-empty @name.</xsl:message>
    </xsl:if>
    <xsl:if test="//*[starts-with(@DEF, 'hanimGen_')] or //*[@DEF = $controllerDEF]">
      <xsl:message terminate="yes">Generated DEF namespace collision: remove prior generated nodes or choose a different controllerDEF/prefix.</xsl:message>
    </xsl:if>
    <xsl:message select="concat('HAnim generator: ', count($joints), ' joint definitions validated.')"/>
    <xsl:apply-templates select="node()">
      <xsl:with-param name="humanoid" tunnel="yes" select="$humanoid"/>
      <xsl:with-param name="joints" tunnel="yes" select="$joints"/>
    </xsl:apply-templates>
  </xsl:template>

  <!-- Inject a deterministic sensor into each segment belonging to a joint. -->
  <xsl:template match="*[local-name()='HAnimSegment']">
    <xsl:param name="humanoid" tunnel="yes" as="element()"/>
    <xsl:param name="joints" tunnel="yes" as="element()*"/>
    <xsl:variable name="joint" select="ancestor::*[local-name()='HAnimJoint'][1]"/>
    <xsl:variable name="idx" select="index-of(for $j in $joints return generate-id($j), generate-id($joint))[1]"/>
    <xsl:copy>
      <xsl:apply-templates select="@*|node()"/>
      <xsl:if test="$injectPickSensors and exists($joint) and exists($idx) and not(*[local-name()='TouchSensor'][@DEF = concat('hanimGen_ts_', format-integer($idx, '0000'))])">
        <xsl:element name="TouchSensor" namespace="{namespace-uri(.)}">
          <xsl:attribute name="DEF" select="concat('hanimGen_ts_', format-integer($idx, '0000'))"/>
          <xsl:attribute name="description" select="concat('Select HAnimJoint ', f:joint-name($joint))"/>
        </xsl:element>
      </xsl:if>
    </xsl:copy>
  </xsl:template>

  <!-- Append the generated event network to the existing Scene. -->
  <xsl:template match="*[local-name()='Scene']">
    <xsl:param name="humanoid" tunnel="yes" as="element()"/>
    <xsl:param name="joints" tunnel="yes" as="element()*"/>
    <xsl:copy>
      <xsl:apply-templates select="@*|node()"/>
      <xsl:call-template name="emit-dispatcher">
        <xsl:with-param name="humanoid" select="$humanoid"/>
        <xsl:with-param name="joints" select="$joints"/>
      </xsl:call-template>
    </xsl:copy>
  </xsl:template>

  <xsl:template name="emit-dispatcher">
    <xsl:param name="humanoid" as="element()"/>
    <xsl:param name="joints" as="element()*"/>
    <xsl:variable name="names" select="for $j in $joints return f:joint-name($j)"/>
    <xsl:variable name="parents" as="xs:integer*">
      <xsl:for-each select="$joints">
        <xsl:variable name="p" select="ancestor::*[local-name()='HAnimJoint'][1]"/>
        <xsl:sequence select="if (empty($p)) then -1 else index-of(for $j in $joints return generate-id($j), generate-id($p))[1] - 1"/>
      </xsl:for-each>
    </xsl:variable>
    <xsl:variable name="firstChildren" as="xs:integer*">
      <xsl:for-each select="$joints">
        <xsl:variable name="self" select="."/>
        <xsl:variable name="child" select="$joints[ancestor::*[local-name()='HAnimJoint'][1] is $self][1]"/>
        <xsl:sequence select="if (empty($child)) then -1 else index-of(for $j in $joints return generate-id($j), generate-id($child))[1] - 1"/>
      </xsl:for-each>
    </xsl:variable>
    <xsl:variable name="prev" as="xs:integer*">
      <xsl:for-each select="$joints">
        <xsl:variable name="self" select="."/>
        <xsl:variable name="p" select="ancestor::*[local-name()='HAnimJoint'][1]"/>
        <xsl:variable name="siblings" select="if (exists($p)) then $joints[ancestor::*[local-name()='HAnimJoint'][1] is $p] else $joints[empty(ancestor::*[local-name()='HAnimJoint'])]"/>
        <xsl:variable name="pos" select="index-of(for $s in $siblings return generate-id($s), generate-id($self))[1]"/>
        <xsl:sequence select="if ($pos gt 1) then index-of(for $j in $joints return generate-id($j), generate-id($siblings[$pos - 1]))[1] - 1 else -1"/>
      </xsl:for-each>
    </xsl:variable>
    <xsl:variable name="next" as="xs:integer*">
      <xsl:for-each select="$joints">
        <xsl:variable name="self" select="."/>
        <xsl:variable name="p" select="ancestor::*[local-name()='HAnimJoint'][1]"/>
        <xsl:variable name="siblings" select="if (exists($p)) then $joints[ancestor::*[local-name()='HAnimJoint'][1] is $p] else $joints[empty(ancestor::*[local-name()='HAnimJoint'])]"/>
        <xsl:variable name="pos" select="index-of(for $s in $siblings return generate-id($s), generate-id($self))[1]"/>
        <xsl:sequence select="if ($pos lt count($siblings)) then index-of(for $j in $joints return generate-id($j), generate-id($siblings[$pos + 1]))[1] - 1 else -1"/>
      </xsl:for-each>
    </xsl:variable>

    <xsl:comment> Generated HAnim joint picker event network. Do not edit by hand. </xsl:comment>
    <xsl:element name="Script" namespace="{namespace-uri($humanoid)}">
      <xsl:attribute name="DEF" select="$controllerDEF"/>
      <xsl:attribute name="directOutput">false</xsl:attribute>
      <xsl:attribute name="url" select="concat('&quot;', $dispatcherUrl, '&quot;')"/>
      <xsl:element name="field" namespace="{namespace-uri($humanoid)}">
        <xsl:attribute name="name">set_pickIndex</xsl:attribute><xsl:attribute name="type">SFInt32</xsl:attribute><xsl:attribute name="accessType">inputOnly</xsl:attribute>
      </xsl:element>
      <xsl:element name="field" namespace="{namespace-uri($humanoid)}">
        <xsl:attribute name="name">jointNames</xsl:attribute><xsl:attribute name="type">MFString</xsl:attribute><xsl:attribute name="accessType">initializeOnly</xsl:attribute>
        <xsl:attribute name="value" select="string-join(for $n in $names return concat('&quot;', $n, '&quot;'), ' ')"/>
      </xsl:element>
      <xsl:for-each select="('parentIndex','firstChildIndex','previousSiblingIndex','nextSiblingIndex')">
        <xsl:variable name="fieldName" select="."/>
        <xsl:variable name="values" select="if ($fieldName='parentIndex') then $parents else if ($fieldName='firstChildIndex') then $firstChildren else if ($fieldName='previousSiblingIndex') then $prev else $next"/>
        <xsl:element name="field" namespace="{namespace-uri($humanoid)}">
          <xsl:attribute name="name" select="$fieldName"/><xsl:attribute name="type">MFInt32</xsl:attribute><xsl:attribute name="accessType">initializeOnly</xsl:attribute>
          <xsl:attribute name="value" select="string-join($values ! string(.), ' ')"/>
        </xsl:element>
      </xsl:for-each>
    </xsl:element>

    <xsl:for-each select="$joints">
      <xsl:variable name="i" select="position()"/>
      <xsl:variable name="suffix" select="format-integer($i, '0000')"/>
      <xsl:element name="BooleanTrigger" namespace="{namespace-uri($humanoid)}">
        <xsl:attribute name="DEF" select="concat('hanimGen_bt_', $suffix)"/>
      </xsl:element>
      <xsl:element name="IntegerTrigger" namespace="{namespace-uri($humanoid)}">
        <xsl:attribute name="DEF" select="concat('hanimGen_it_', $suffix)"/>
        <xsl:attribute name="integerKey" select="$i - 1"/>
      </xsl:element>
      <xsl:element name="ROUTE" namespace="{namespace-uri($humanoid)}">
        <xsl:attribute name="fromNode" select="concat('hanimGen_ts_', $suffix)"/><xsl:attribute name="fromField">touchTime</xsl:attribute>
        <xsl:attribute name="toNode" select="concat('hanimGen_bt_', $suffix)"/><xsl:attribute name="toField">set_triggerTime</xsl:attribute>
      </xsl:element>
      <xsl:element name="ROUTE" namespace="{namespace-uri($humanoid)}">
        <xsl:attribute name="fromNode" select="concat('hanimGen_bt_', $suffix)"/><xsl:attribute name="fromField">triggerTrue</xsl:attribute>
        <xsl:attribute name="toNode" select="concat('hanimGen_it_', $suffix)"/><xsl:attribute name="toField">set_boolean</xsl:attribute>
      </xsl:element>
      <xsl:element name="ROUTE" namespace="{namespace-uri($humanoid)}">
        <xsl:attribute name="fromNode" select="concat('hanimGen_it_', $suffix)"/><xsl:attribute name="fromField">triggerValue</xsl:attribute>
        <xsl:attribute name="toNode" select="$controllerDEF"/><xsl:attribute name="toField">set_pickIndex</xsl:attribute>
      </xsl:element>
    </xsl:for-each>
  </xsl:template>
</xsl:stylesheet>
