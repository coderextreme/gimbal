<?xml version="1.0" encoding="UTF-8"?>
<xsl:stylesheet version="3.0"
  xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
  xmlns:xs="http://www.w3.org/2001/XMLSchema"
  xmlns:f="urn:hanim-gimbal-migration"
  exclude-result-prefixes="xs f">

  <xsl:output method="xml" encoding="UTF-8" indent="yes"/>
  <xsl:global-context-item use="required"/>

  <!-- Principal input: the arbitrary humanoid X3D document.
       Secondary input: the existing HAnimGimbalJointController18.x3d UI/controller template. -->
  <xsl:param name="controller-template-uri" as="xs:string" required="yes"/>
  <xsl:param name="controller-def" as="xs:string" select="'controller'"/>
  <xsl:param name="humanoid-def" as="xs:string" select="'humanoid'"/>
  <xsl:param name="max-joint-name-length" as="xs:integer" select="96"/>
  <xsl:param name="script-output-uri" as="xs:string" required="yes"/>
  <xsl:param name="script-url" as="xs:string" select="'HAnimGimbalController.js'"/>

  <xsl:variable name="source-document" as="document-node()" select="root(.)"/>
  <xsl:variable name="source-humanoids" as="element()*"
    select="$source-document//*[local-name()='HAnimHumanoid'][not(@USE)]"/>
  <xsl:variable name="source-humanoid" as="element()" select="$source-humanoids[1]"/>
  <xsl:variable name="joints" as="element()*"
    select="$source-humanoid//*[local-name()='HAnimJoint'][not(@USE)]"/>
  <xsl:variable name="template-document" as="document-node()"
    select="doc($controller-template-uri)"/>
  <xsl:variable name="template-controller" as="element()?"
    select="$template-document//*[@DEF=$controller-def][local-name()='Script'][1]"/>
  <xsl:variable name="script-source" as="xs:string"
    select="if ($template-controller/@url)
            then substring(string($template-controller/@url), 2,
                           string-length(string($template-controller/@url)) - 2)
            else ''"/>
  <xsl:variable name="legacy-overlay" as="xs:boolean" select="
    exists($source-humanoid//*[local-name()='TouchSensor'][starts-with(@DEF, 'ts_')])
    and exists($source-humanoid//*[local-name()='Transform'][starts-with(@DEF, 'jx_')])
    and exists($source-humanoid//*[local-name()='Coordinate'][starts-with(@DEF, 'lc_')])
    and exists($source-humanoid//*[local-name()='Appearance'][starts-with(@DEF, 'ap_') or starts-with(@DEF, 'apl_')])"/>

  <xsl:function name="f:index" as="xs:integer">
    <xsl:param name="joint" as="element()"/>
    <xsl:sequence select="count($joints[. &lt;&lt; $joint]) + 1"/>
  </xsl:function>

  <xsl:function name="f:joint-def" as="xs:string">
    <xsl:param name="joint" as="element()"/>
    <xsl:sequence select="if (normalize-space(string($joint/@DEF)) != '')
      then string($joint/@DEF)
      else concat('gimbal_hj_', format-integer(f:index($joint), '0000'))"/>
  </xsl:function>

  <xsl:function name="f:parent" as="element()?">
    <xsl:param name="joint" as="element()"/>
    <xsl:sequence select="$joint/ancestor::*[local-name()='HAnimJoint'][not(@USE)][1]"/>
  </xsl:function>

  <xsl:function name="f:children" as="element()*">
    <xsl:param name="joint" as="element()"/>
    <xsl:sequence select="$joints[ancestor::*[local-name()='HAnimJoint'][not(@USE)][1] is $joint]"/>
  </xsl:function>

  <xsl:function name="f:center" as="xs:string">
    <xsl:param name="joint" as="element()"/>
    <xsl:sequence select="normalize-space(if (normalize-space(string($joint/@center)) != '')
      then string($joint/@center) else '0 0 0')"/>
  </xsl:function>

  <xsl:function name="f:leaf-end" as="xs:string">
    <xsl:param name="joint" as="element()"/>
    <xsl:variable name="p" select="tokenize(f:center($joint), '\s+')"/>
    <xsl:sequence select="concat(f:center($joint), ' ', $p[1], ' ', format-number(xs:double($p[2]) + 0.03, '0.########'), ' ', $p[3])"/>
  </xsl:function>

  <xsl:function name="f:node-id" as="xs:string">
    <xsl:param name="prefix" as="xs:string"/>
    <xsl:param name="joint" as="element()"/>
    <xsl:sequence select="concat($prefix, format-integer(f:index($joint), '0000'))"/>
  </xsl:function>

  <xsl:function name="f:script-arrays" as="xs:string">
    <xsl:variable name="name-array" select="string-join(
      for $j in $joints return concat('&quot;', string($j/@name), '&quot;'), ', ')"/>
    <xsl:variable name="parent-array" select="string-join(
      for $j in $joints
      return if (exists(f:parent($j)))
             then concat('&quot;', string(f:parent($j)/@name), '&quot;')
             else 'null', ', ')"/>
    <xsl:sequence select="concat('var names = [', $name-array,
      ']; var parentName = [', $parent-array, '];')"/>
  </xsl:function>

  <!-- Replace JavaScript regions using literal string boundaries. XPath/XSD
       regular expressions do not support JavaScript-style [\s\S] or lazy
       quantifiers, so regex-based source rewriting is intentionally avoided. -->
  <xsl:function name="f:replace-region" as="xs:string">
    <xsl:param name="source" as="xs:string"/>
    <xsl:param name="start-marker" as="xs:string"/>
    <xsl:param name="end-marker" as="xs:string"/>
    <xsl:param name="replacement" as="xs:string"/>
    <xsl:variable name="after-start" select="substring-after($source, $start-marker)"/>
    <xsl:sequence select="
      if (not(contains($source, $start-marker)) or not(contains($after-start, $end-marker)))
      then error(QName('urn:hanim-gimbal-migration', 'SCRIPT-REGION'),
                 concat('Cannot find JavaScript region: ', $start-marker))
      else concat(substring-before($source, $start-marker),
                  $replacement,
                  substring-after($after-start, $end-marker))"/>
  </xsl:function>

  <xsl:function name="f:updated-script" as="xs:string">
    <xsl:param name="old-script" as="xs:string"/>
    <xsl:variable name="after-names" select="substring-after($old-script, 'var names = [')"/>
    <xsl:variable name="after-parent-marker" select="substring-after($after-names, 'var parentName = [')"/>
    <xsl:variable name="arrays-replaced" as="xs:string"
      select="if (contains($old-script, 'var names = [')
              and contains($after-names, 'var parentName = [')
              and contains($after-parent-marker, '];'))
              then concat(substring-before($old-script, 'var names = ['),
                          f:script-arrays(),
                          substring-after($after-parent-marker, '];'))
              else error(QName('urn:hanim-gimbal-migration', 'JOINT-ARRAYS'),
                         'Cannot locate both names and parentName arrays in controller script.')"/>
    <xsl:variable name="lnames-replaced" as="xs:string"
      select="f:replace-region($arrays-replaced,
        'var lnames = [', '];', 'var lnames = names.slice();')"/>
    <xsl:variable name="pick-start" select="'function pick_'"/>
    <xsl:variable name="dispatcher" select="
      'function set_pickIndex(index) { if (typeof index === &quot;number&quot; &amp;&amp; index &gt;= 0 &amp;&amp; index &lt; names.length &amp;&amp; Math.floor(index) === index) toggle(index); }'"/>
    <xsl:sequence select="
      if (contains($lnames-replaced, $pick-start))
      then concat(substring-before($lnames-replaced, $pick-start), $dispatcher)
      else error(QName('urn:hanim-gimbal-migration', 'PICK-FUNCTIONS'),
                 'Cannot find legacy function pick_ declarations in controller script.')"/>
  </xsl:function>

  <xsl:template match="/">
    <xsl:if test="count($source-humanoids) != 1">
      <xsl:message terminate="yes">Expected exactly one DEF'd HAnimHumanoid in the input document; found <xsl:value-of select="count($source-humanoids)"/>.</xsl:message>
    </xsl:if>
    <xsl:if test="empty($joints)">
      <xsl:message terminate="yes">The input HAnimHumanoid contains no DEF'd HAnimJoint nodes.</xsl:message>
    </xsl:if>
    <xsl:if test="empty($template-controller)">
      <xsl:message terminate="yes">Controller template does not contain Script DEF="<xsl:value-of select="$controller-def"/>".</xsl:message>
    </xsl:if>
    <xsl:if test="not(starts-with($script-source, 'ecmascript:'))">
      <xsl:message terminate="yes">The controller template Script URL is not the expected inline ecmascript source.</xsl:message>
    </xsl:if>
    <xsl:if test="contains(f:updated-script($script-source), 'function pick_')">
      <xsl:message terminate="yes">Could not remove the legacy per-joint pick functions from the controller template. Check the template Script source format.</xsl:message>
    </xsl:if>
    <xsl:if test="not(contains(f:updated-script($script-source), f:script-arrays()))
      or not(contains(f:updated-script($script-source), 'var lnames = names.slice();'))">
      <xsl:message terminate="yes">Could not replace the controller's legacy joint-name arrays. Check the template Script source format.</xsl:message>
    </xsl:if>

    <!-- Validate HAnimJoint names before generating identifiers or code. -->
    <xsl:for-each select="$joints">
      <xsl:variable name="n" select="string(@name)"/>
      <xsl:if test="normalize-space($n) = '' or string-length($n) gt $max-joint-name-length
        or not(matches($n, '^[A-Za-z_][A-Za-z0-9_.-]*$'))">
        <xsl:message terminate="yes">Rejected HAnimJoint name at joint <xsl:value-of select="f:index(.)"/>: [<xsl:value-of select="$n"/>]. Expected 1-<xsl:value-of select="$max-joint-name-length"/> characters matching [A-Za-z_][A-Za-z0-9_.-]*.</xsl:message>
      </xsl:if>
    </xsl:for-each>
    <xsl:for-each-group select="$joints" group-by="string(@name)">
      <xsl:if test="count(current-group()) gt 1">
        <xsl:message terminate="yes">Duplicate HAnimJoint name rejected: <xsl:value-of select="current-grouping-key()"/>.</xsl:message>
      </xsl:if>
    </xsl:for-each-group>
    <xsl:for-each-group select="$source-document//*[@DEF]/@DEF" group-by="string(.)">
      <xsl:if test="count(current-group()) gt 1">
        <xsl:message terminate="yes">Duplicate DEF in source humanoid document: <xsl:value-of select="current-grouping-key()"/>.</xsl:message>
      </xsl:if>
    </xsl:for-each-group>
    <xsl:if test="exists($source-document//*[@DEF='humanoid'][not(. is $source-humanoid)])">
      <xsl:message terminate="yes">The source document already uses DEF="humanoid" outside the selected HAnimHumanoid; the controller reserves this DEF.</xsl:message>
    </xsl:if>
    <xsl:for-each select="$source-humanoid//*[@USE][not(@USE = $source-humanoid//*[@DEF]/@DEF)]">
      <xsl:message terminate="yes">Unresolved or external USE reference inside HAnimHumanoid: <xsl:value-of select="@USE"/>. The generated controller imports the humanoid subtree, so every USE target must be defined inside that subtree.</xsl:message>
    </xsl:for-each>
    <xsl:for-each select="$source-humanoid//*[@DEF]">
      <xsl:variable name="d" select="string(@DEF)"/>
      <xsl:if test="exists($template-document//*[@DEF=$d][not(ancestor::*[local-name()='HAnimHumanoid'][@DEF='humanoid'])])">
        <xsl:message terminate="yes">DEF collision with controller template: <xsl:value-of select="$d"/>.</xsl:message>
      </xsl:if>
    </xsl:for-each>
    <xsl:for-each select="$joints[@DEF]">
      <xsl:if test="not(matches(string(@DEF), '^[A-Za-z_][A-Za-z0-9_.-]*$'))">
        <xsl:message terminate="yes">Invalid existing HAnimJoint DEF: <xsl:value-of select="@DEF"/>.</xsl:message>
      </xsl:if>
    </xsl:for-each>
    <xsl:if test="exists($source-document//*[@DEF[starts-with(., 'gimbal_')]])">
      <xsl:message terminate="yes">Source document already uses reserved generated DEF prefix gimbal_.</xsl:message>
    </xsl:if>

    <xsl:result-document href="{$script-output-uri}" method="text" encoding="UTF-8">
      <xsl:value-of select="substring-after(f:updated-script($script-source), 'ecmascript:')"/>
    </xsl:result-document>
    <xsl:apply-templates select="$template-document/*" mode="template-copy"/>
  </xsl:template>

  <!-- Copy the controller template, replacing its demonstration humanoid with
       the validated input humanoid. -->
  <xsl:template match="@*|node()" mode="template-copy">
    <xsl:copy>
      <xsl:apply-templates select="@*|node()" mode="template-copy"/>
    </xsl:copy>
  </xsl:template>

  <xsl:template match="*[local-name()='Scene']" mode="template-copy">
    <xsl:copy>
      <xsl:apply-templates select="@*|node()" mode="template-copy"/>
      <xsl:call-template name="emit-triggers-and-routes"/>
    </xsl:copy>
  </xsl:template>

  <xsl:template match="*[local-name()='HAnimHumanoid'][@DEF='humanoid']" mode="template-copy">
    <xsl:apply-templates select="$source-humanoid" mode="source-humanoid-copy">
      <xsl:with-param name="force-humanoid-def" select="$humanoid-def" tunnel="yes"/>
    </xsl:apply-templates>
  </xsl:template>

  <!-- Old per-joint routes and previously generated trigger nodes are obsolete. -->
  <xsl:template match="*[local-name()='ROUTE'][@toNode='controller' and starts-with(@toField, 'pick_')]" mode="template-copy"/>
  <xsl:template match="*[starts-with(@DEF, 'gimbal_bt_') or starts-with(@DEF, 'gimbal_it_')]" mode="template-copy"/>

  <xsl:template match="*[local-name()='Script'][@DEF='controller']" mode="template-copy">
    <xsl:copy>
      <xsl:apply-templates select="@* except @url" mode="template-copy"/>
      <xsl:attribute name="url" select="concat(codepoints-to-string(34), $script-url, codepoints-to-string(34))"/>
      <xsl:apply-templates select="node()" mode="template-copy"/>
      <field accessType="inputOnly" type="SFInt32" name="set_pickIndex"/>
    </xsl:copy>
  </xsl:template>

  <xsl:template match="*[local-name()='field'][parent::*[local-name()='Script'][@DEF='controller']][starts-with(@name, 'pick_')]" mode="template-copy"/>

  <xsl:template match="*[local-name()='field'][parent::*[local-name()='Script'][@DEF='controller']][@name=('joints','mats','lmats','jxf','lcoords')]" mode="template-copy">
    <xsl:copy>
      <xsl:apply-templates select="@*" mode="template-copy"/>
      <xsl:choose>
        <xsl:when test="@name='joints'">
          <xsl:for-each select="$joints"><HAnimJoint USE="{f:joint-def(.)}"/></xsl:for-each>
        </xsl:when>
        <xsl:when test="@name='mats'">
          <xsl:for-each select="$joints"><Material USE="{f:node-id('gimbal_mat_', .)}"/></xsl:for-each>
        </xsl:when>
        <xsl:when test="@name='lmats'">
          <xsl:for-each select="$joints"><Material USE="{f:node-id('gimbal_lmat_', .)}"/></xsl:for-each>
        </xsl:when>
        <xsl:when test="@name='jxf'">
          <xsl:for-each select="$joints"><Transform USE="{f:node-id('gimbal_jxf_', .)}"/></xsl:for-each>
        </xsl:when>
        <xsl:when test="@name='lcoords'">
          <xsl:for-each select="$joints">
            <xsl:variable name="j" select="."/>
            <xsl:variable name="count" select="max((1, count(f:children($j))))"/>
            <xsl:for-each select="1 to $count">
              <Coordinate USE="{concat(f:node-id('gimbal_lcoord_', $j), '_', format-integer(., '000'))}"/>
            </xsl:for-each>
          </xsl:for-each>
        </xsl:when>
      </xsl:choose>
    </xsl:copy>
  </xsl:template>

  <!-- Source humanoid copy: retain the humanoid and all source geometry, but
       ensure every joint definition has a usable DEF and attach controller overlays. -->
  <xsl:template match="*[local-name()='TouchSensor'][starts-with(@DEF, 'ts_')] | *[local-name()='Transform'][starts-with(@DEF, 'jx_')] | *[local-name()='Shape'][.//*[local-name()='Appearance'][starts-with(@DEF, 'ap_') or starts-with(@DEF, 'apl_') or starts-with(@USE, 'ap_') or starts-with(@USE, 'apl_')]]" mode="source-humanoid-copy">
    <xsl:if test="not($legacy-overlay)"><xsl:next-match/></xsl:if>
  </xsl:template>

  <xsl:template match="@*|node()" mode="source-humanoid-copy">
    <xsl:copy><xsl:apply-templates select="@*|node()" mode="source-humanoid-copy"/></xsl:copy>
  </xsl:template>

  <xsl:template match="*[local-name()='HAnimHumanoid'][not(@USE)]" mode="source-humanoid-copy">
    <xsl:param name="force-humanoid-def" as="xs:string" tunnel="yes" select="'humanoid'"/>
    <xsl:copy>
      <xsl:apply-templates select="@* except @DEF" mode="source-humanoid-copy"/>
      <xsl:attribute name="DEF" select="$force-humanoid-def"/>
      <xsl:apply-templates select="node()" mode="source-humanoid-copy"/>
    </xsl:copy>
  </xsl:template>

  <xsl:template match="*[local-name()='HAnimJoint'][not(@USE)]" mode="source-humanoid-copy">
    <xsl:variable name="j" select="."/>
    <xsl:copy>
      <xsl:apply-templates select="@* except @DEF" mode="source-humanoid-copy"/>
      <xsl:attribute name="DEF" select="f:joint-def($j)"/>
      <xsl:apply-templates select="node()" mode="source-humanoid-copy"/>
      <xsl:if test="empty(*[local-name()='HAnimSegment'])">
        <xsl:element name="HAnimSegment" namespace="{namespace-uri(.)}">
          <xsl:attribute name="name" select="concat(string(@name), '_gimbal_controller_segment')"/>
          <xsl:call-template name="emit-joint-overlay"><xsl:with-param name="joint" select="$j"/></xsl:call-template>
        </xsl:element>
      </xsl:if>
    </xsl:copy>
  </xsl:template>

  <xsl:template match="*[local-name()='HAnimSegment'][parent::*[local-name()='HAnimJoint'][not(@USE)]][not(preceding-sibling::*[local-name()='HAnimSegment'])]" mode="source-humanoid-copy">
    <xsl:variable name="j" select="parent::*"/>
    <xsl:copy>
      <xsl:apply-templates select="@*|node()" mode="source-humanoid-copy"/>
      <xsl:call-template name="emit-joint-overlay"><xsl:with-param name="joint" select="$j"/></xsl:call-template>
    </xsl:copy>
  </xsl:template>

  <xsl:template name="emit-joint-overlay">
    <xsl:param name="joint" as="element()" required="yes"/>
    <xsl:variable name="idx" select="f:index($joint)"/>
    <xsl:variable name="base-color" select="if (starts-with(string($joint/@name), 'l_')) then '0.35 0.55 0.95'
      else if (starts-with(string($joint/@name), 'r_')) then '0.95 0.45 0.35' else '0.4 0.8 0.4'"/>
    <TouchSensor DEF="{f:node-id('gimbal_ts_', $joint)}" description="{string($joint/@name)}"/>
    <Transform DEF="{f:node-id('gimbal_jxf_', $joint)}" translation="{f:center($joint)}">
      <Shape>
        <Appearance><Material DEF="{f:node-id('gimbal_mat_', $joint)}" diffuseColor="{$base-color}"/></Appearance>
        <Sphere radius="0.03"/>
      </Shape>
    </Transform>
    <xsl:variable name="kids" select="f:children($joint)"/>
    <xsl:choose>
      <xsl:when test="exists($kids)">
        <xsl:for-each select="$kids">
          <Shape>
            <xsl:choose>
              <xsl:when test="position()=1">
                <Appearance DEF="{f:node-id('gimbal_lapp_', $joint)}">
                  <Material DEF="{f:node-id('gimbal_lmat_', $joint)}" diffuseColor="0 0 0" emissiveColor="{$base-color}"/>
                  <LineProperties linewidthScaleFactor="6"/>
                </Appearance>
              </xsl:when>
              <xsl:otherwise><Appearance USE="{f:node-id('gimbal_lapp_', $joint)}"/></xsl:otherwise>
            </xsl:choose>
            <LineSet vertexCount="2">
              <Coordinate DEF="{concat(f:node-id('gimbal_lcoord_', $joint), '_', format-integer(position()-1, '000'))}"
                point="{concat(f:center($joint), ' ', f:center(.))}"/>
            </LineSet>
          </Shape>
        </xsl:for-each>
      </xsl:when>
      <xsl:otherwise>
        <Shape>
          <Appearance DEF="{f:node-id('gimbal_lapp_', $joint)}">
            <Material DEF="{f:node-id('gimbal_lmat_', $joint)}" diffuseColor="0 0 0" emissiveColor="{$base-color}"/>
            <LineProperties linewidthScaleFactor="6"/>
          </Appearance>
          <LineSet vertexCount="2">
            <Coordinate DEF="{concat(f:node-id('gimbal_lcoord_', $joint), '_000')}"
              point="{f:leaf-end($joint)}"/>
          </LineSet>
        </Shape>
      </xsl:otherwise>
    </xsl:choose>
  </xsl:template>

  <xsl:template name="emit-triggers-and-routes">
    <xsl:for-each select="$joints">
      <xsl:variable name="idx" select="f:index(.)"/>
      <BooleanTrigger DEF="{f:node-id('gimbal_bt_', .)}"/>
      <IntegerTrigger DEF="{f:node-id('gimbal_it_', .)}" integerKey="{$idx - 1}"/>
      <ROUTE fromNode="{f:node-id('gimbal_ts_', .)}" fromField="touchTime"
        toNode="{f:node-id('gimbal_bt_', .)}" toField="set_triggerTime"/>
      <ROUTE fromNode="{f:node-id('gimbal_bt_', .)}" fromField="triggerTrue"
        toNode="{f:node-id('gimbal_it_', .)}" toField="set_boolean"/>
      <ROUTE fromNode="{f:node-id('gimbal_it_', .)}" fromField="triggerValue"
        toNode="{$controller-def}" toField="set_pickIndex"/>
    </xsl:for-each>
  </xsl:template>
</xsl:stylesheet>
