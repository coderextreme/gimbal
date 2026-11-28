import urllib.request
import xml.etree.ElementTree as ET
import copy
import re
import os
import logging

# Configure logging
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    datefmt="%H:%M:%S"
)
logger = logging.getLogger("HAnimMerger")

URL_SOURCE = "https://raw.githubusercontent.com/coderextreme/X3DJSONLD/refs/heads/main/gltf/StandardHumanoid.x3d"
URL_TARGET = "https://raw.githubusercontent.com/coderextreme/X3DJSONLD/refs/heads/main/gltf/HAnimGimbalJointController.x3d"
OUTPUT_FILE = "HAnimGimbalJointController_updated.x3d"

def fetch_data(source_path_or_url):
    """Load content from a local file if it exists, otherwise download via HTTP."""
    if os.path.exists(source_path_or_url):
        logger.info("Loading local file: %s", source_path_or_url)
        with open(source_path_or_url, "rb") as f:
            return f.read()
    logger.info("Downloading from: %s", source_path_or_url)
    req = urllib.request.Request(source_path_or_url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req) as resp:
        return resp.read()

def local_tag(elem):
    """Strip XML namespace from tag name."""
    return elem.tag.split("}")[-1] if "}" in elem.tag else elem.tag

def get_node_keys(elem):
    """
    Return all normalized keys for an element (matches both name and DEF,
    with or without 'hanim_' prefixes).
    """
    keys = set()
    name = elem.attrib.get("name")
    def_name = elem.attrib.get("DEF")

    for raw in (name, def_name):
        if not raw:
            continue
        cleaned = raw.strip()
        keys.add(cleaned)
        if cleaned.startswith("hanim_"):
            keys.add(cleaned[6:])
        else:
            keys.add(f"hanim_{cleaned}")
    return keys

def primary_key(elem):
    """Preferred human-readable identifier for logging."""
    return elem.attrib.get("name") or elem.attrib.get("DEF") or "unnamed"

def index_nodes(root, target_tags):
    """
    Map every normalized key to its XML element.
    Ignores USE reference instances.
    """
    key_map = {}
    node_set = set()
    for elem in root.iter():
        if local_tag(elem) in target_tags:
            if "USE" in elem.attrib:
                continue
            node_set.add(elem)
            for k in get_node_keys(elem):
                key_map[k] = elem
    return key_map, node_set

def would_create_cycle(parent_elem, child_elem):
    """Detect if appending child_elem to parent_elem would introduce a circular reference."""
    for descendant in child_elem.iter():
        if descendant is parent_elem:
            return True
    return False

def graft_missing_subtrees(src_parent, tgt_parent, target_node_map, target_elements, stats):
    """
    Traverse the source hierarchy top-down.
    If a child node is missing in the target, deep-copy and graft it under tgt_parent.
    If it already exists in the target, recurse down to graft missing sub-children.
    """
    for child in list(src_parent):
        tag = local_tag(child)
        if tag not in ("HAnimJoint", "HAnimSegment"):
            continue
        if "USE" in child.attrib:
            continue

        child_keys = get_node_keys(child)
        match_in_target = None
        for k in child_keys:
            if k in target_node_map:
                match_in_target = target_node_map[k]
                break

        if match_in_target is None:
            # Node is completely missing in target -> deep-copy and graft
            p_key = primary_key(child)
            logger.info("Grafting missing %s '%s' under '%s'", tag, p_key, primary_key(tgt_parent))

            new_node = copy.deepcopy(child)
            if would_create_cycle(tgt_parent, new_node):
                logger.error("Aborting graft for '%s': would create an XML cycle!", p_key)
                continue

            tgt_parent.append(new_node)

            # Register all newly added nodes into target maps so descendants aren't duplicated
            for added_elem in new_node.iter():
                added_tag = local_tag(added_elem)
                if added_tag in ("HAnimJoint", "HAnimSegment") and "USE" not in added_elem.attrib:
                    target_elements.add(added_elem)
                    for k in get_node_keys(added_elem):
                        target_node_map[k] = added_elem
                    if added_tag == "HAnimJoint":
                        stats["joints_added"] += 1
                    else:
                        stats["segments_added"] += 1
        else:
            # Node already exists in target -> recurse into children to find deeper missing nodes
            graft_missing_subtrees(child, match_in_target, target_node_map, target_elements, stats)

def main():
    logger.info("Starting H-Anim merge process")
    src_data = fetch_data(URL_SOURCE)
    tgt_data = fetch_data(URL_TARGET)

    logger.info("Parsing XML documents...")
    # Register namespaces to preserve valid X3D tag names without ns0 prefixes
    ns_matches = re.findall(r'xmlns(?::(\w+))?="([^"]+)"', tgt_data.decode("utf-8", errors="ignore"))
    for prefix, uri in ns_matches:
        ET.register_namespace(prefix, uri)

    src_root = ET.fromstring(src_data)
    tgt_root = ET.fromstring(tgt_data)

    target_joints, tgt_joint_nodes = index_nodes(tgt_root, {"HAnimJoint"})
    target_segments, tgt_seg_nodes = index_nodes(tgt_root, {"HAnimSegment"})

    src_joints, src_joint_nodes = index_nodes(src_root, {"HAnimJoint"})
    src_segments, src_seg_nodes = index_nodes(src_root, {"HAnimSegment"})

    logger.info("Target has %d unique Joints and %d Segments", len(tgt_joint_nodes), len(tgt_seg_nodes))
    logger.info("Source has %d unique Joints and %d Segments", len(src_joint_nodes), len(src_seg_nodes))

    # Locate humanoid containers
    tgt_humanoid = next((e for e in tgt_root.iter() if local_tag(e) == "HAnimHumanoid"), None)
    src_humanoid = next((e for e in src_root.iter() if local_tag(e) == "HAnimHumanoid"), None)

    if tgt_humanoid is None or src_humanoid is None:
        logger.error("Could not find <HAnimHumanoid> in both source and target files!")
        return

    # Combined map of all target skeleton nodes
    all_target_nodes = {**target_joints, **target_segments}
    all_target_elements = tgt_joint_nodes | tgt_seg_nodes

    stats = {"joints_added": 0, "segments_added": 0, "use_added": 0}

    logger.info("Performing top-down hierarchical grafting...")
    graft_missing_subtrees(src_humanoid, tgt_humanoid, all_target_nodes, all_target_elements, stats)

    logger.info("Skeleton update completed: added %d Joint(s) and %d Segment(s)", 
                stats["joints_added"], stats["segments_added"])

    # Update <HAnimJoint USE="..." containerField="joints"/> lists safely
    logger.info("Updating Humanoid USE reference lists...")
    existing_uses = {
        child.attrib.get("USE")
        for child in tgt_humanoid
        if "USE" in child.attrib
    }

    ns_prefix = ""
    if "}" in tgt_humanoid.tag:
        ns_prefix = tgt_humanoid.tag.split("}")[0] + "}"

    for elem in all_target_elements:
        tag = local_tag(elem)
        def_name = elem.attrib.get("DEF")
        if not def_name:
            continue
        if def_name not in existing_uses:
            cfield = "joints" if tag == "HAnimJoint" else "segments"
            use_node = ET.Element(f"{ns_prefix}{tag}", attrib={
                "USE": def_name,
                "containerField": cfield
            })
            tgt_humanoid.append(use_node)
            existing_uses.add(def_name)
            stats["use_added"] += 1

    logger.info("Added %d missing USE reference nodes to <HAnimHumanoid>", stats["use_added"])

    # Format and write output
    logger.info("Serializing updated XML...")
    ET.indent(tgt_root, space="  ")
    out_xml = ET.tostring(tgt_root, encoding="utf-8", xml_declaration=True).decode("utf-8")

    # Preserve DOCTYPE header if present in the target
    doctype_match = re.search(r'(<!DOCTYPE\s+X3D[^>]*>)', tgt_data.decode("utf-8", errors="ignore"))
    if doctype_match:
        doctype = doctype_match.group(1)
        out_xml = re.sub(r'(\?>)', r'\1\n' + doctype, out_xml, count=1)

    with open(OUTPUT_FILE, "w", encoding="utf-8") as f:
        f.write(out_xml)

    logger.info("Merged X3D file successfully written to: %s", OUTPUT_FILE)

if __name__ == "__main__":
    main()
