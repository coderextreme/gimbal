import urllib.request
import xml.etree.ElementTree as ET
import copy
import re
import os
import logging

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    datefmt="%H:%M:%S"
)
logger = logging.getLogger("HAnimMerger")

URL_SOURCE = "https://raw.githubusercontent.com/coderextreme/X3DJSONLD/refs/heads/main/gltf/StandardHumanoid.x3d"
URL_TARGET = "https://raw.githubusercontent.com/coderextreme/X3DJSONLD/refs/heads/main/gltf/HAnimGimbalJointController.x3d"
OUTPUT_FILE = "HAnimGimbalJointController8.x3d"

def fetch_data(source_path_or_url):
    """Load content from a local file if present, otherwise download via HTTP."""
    local_candidate = os.path.basename(source_path_or_url)
    if os.path.exists(local_candidate):
        logger.info("Loading local file: %s", local_candidate)
        with open(local_candidate, "rb") as f:
            return f.read()
    if os.path.exists(source_path_or_url):
        logger.info("Loading local path: %s", source_path_or_url)
        with open(source_path_or_url, "rb") as f:
            return f.read()
    logger.info("Downloading from URL: %s", source_path_or_url)
    req = urllib.request.Request(source_path_or_url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req) as resp:
        return resp.read()

def local_tag(elem):
    return elem.tag.split("}")[-1] if "}" in elem.tag else elem.tag

def get_ns_prefix(root):
    return root.tag.split("}")[0] + "}" if "}" in root.tag else ""

def is_geometry_node(elem):
    """Check if the node represents visual/renderable geometry."""
    tag = local_tag(elem)
    return tag in (
        "Shape", "Transform", "Group", "Switch", "Billboard",
        "IndexedFaceSet", "IndexedLineSet", "IndexedTriangleSet",
        "Appearance", "Material", "Coordinate"
    )

def is_hanim_structure(elem):
    return local_tag(elem) in ("HAnimJoint", "HAnimSegment", "HAnimSite")

def get_hanim_name(elem):
    """Strictly resolve the H-Anim name attribute."""
    name = elem.attrib.get("name")
    if name:
        return name.strip()
    # Fallback only if name attribute is entirely absent
    def_name = elem.attrib.get("DEF", "")
    if def_name.startswith("hanim_"):
        return def_name[6:]
    return def_name or None

def index_by_name(root, target_tags):
    """Index non-USE elements strictly by their 'name' attribute."""
    mapping = {}
    for elem in root.iter():
        if local_tag(elem) in target_tags and "USE" not in elem.attrib:
            name = get_hanim_name(elem)
            if name:
                mapping[name] = elem
    return mapping

def extract_geometry_children(elem):
    """Return deep copies of all geometry and visual children from a node."""
    geo_nodes = []
    for child in elem:
        if is_geometry_node(child):
            geo_nodes.append(copy.deepcopy(child))
    return geo_nodes

def apply_geometry_and_sensor(tgt_elem, src_elem, ns_prefix):
    """
    Take geometry from src_elem into tgt_elem, preserve existing TouchSensors,
    and ensure a TouchSensor applies to the geometry.
    """
    name = get_hanim_name(tgt_elem)
    tag = local_tag(tgt_elem)

    # 1. Collect existing TouchSensors already in target
    existing_sensors = [c for c in tgt_elem if local_tag(c) == "TouchSensor"]

    # 2. Remove old visual geometry from target
    for child in list(tgt_elem):
        if is_geometry_node(child):
            tgt_elem.remove(child)

    # 3. Transfer geometry from StandardHumanoid
    src_geo = extract_geometry_children(src_elem)
    for g in src_geo:
        tgt_elem.append(g)

    # 4. Ensure a TouchSensor is sibling to the geometry
    if src_geo:
        if not existing_sensors:
            sensor_def = f"hanim_{name}_TouchSensor"
            sensor = ET.Element(f"{ns_prefix}TouchSensor", attrib={
                "DEF": sensor_def,
                "description": f"Touch {name} {tag}"
            })
            tgt_elem.append(sensor)
            logger.debug("Attached new TouchSensor '%s' to %s '%s'", sensor_def, tag, name)
        else:
            for s in existing_sensors:
                if s not in tgt_elem:
                    tgt_elem.append(s)

def graft_skeleton(src_parent, tgt_parent, tgt_joints, tgt_segments, ns_prefix, stats):
    """
    Traverse source skeleton top-down. Matches joints and segments by 'name'.
    Grafts missing nodes and transfers geometry from source.
    """
    for child in list(src_parent):
        tag = local_tag(child)
        if tag not in ("HAnimJoint", "HAnimSegment") or "USE" in child.attrib:
            continue

        name = get_hanim_name(child)
        if not name:
            continue

        target_map = tgt_joints if tag == "HAnimJoint" else tgt_segments
        match = target_map.get(name)

        if match is None:
            # Node is missing in target: create new node with hanim_ DEF
            logger.info("Moving missing %s '%s' to target under parent '%s'",
                        tag, name, get_hanim_name(tgt_parent) or "root")
            new_node = ET.Element(f"{ns_prefix}{tag}", attrib={
                "name": name,
                "DEF": f"hanim_{name}"
            })
            for attr in ("center", "translation", "rotation", "scale", "scaleOrientation", "bboxCenter", "bboxSize"):
                if attr in child.attrib:
                    new_node.attrib[attr] = child.attrib[attr]

            apply_geometry_and_sensor(new_node, child, ns_prefix)
            tgt_parent.append(new_node)
            target_map[name] = new_node

            if tag == "HAnimJoint":
                stats["joints_added"] += 1
            else:
                stats["segments_added"] += 1

            graft_skeleton(child, new_node, tgt_joints, tgt_segments, ns_prefix, stats)
        else:
            # Node exists: update its geometry from StandardHumanoid
            apply_geometry_and_sensor(match, child, ns_prefix)
            graft_skeleton(child, match, tgt_joints, tgt_segments, ns_prefix, stats)

def main():
    logger.info("Reading source (StandardHumanoid) and target (HAnimGimbalJointController)...")
    src_data = fetch_data(URL_SOURCE)
    tgt_data = fetch_data(URL_TARGET)

    # Register default XML namespaces
    ns_matches = re.findall(r'xmlns(?::(\w+))?="([^"]+)"', tgt_data.decode("utf-8", errors="ignore"))
    for prefix, uri in ns_matches:
        ET.register_namespace(prefix, uri)

    src_root = ET.fromstring(src_data)
    tgt_root = ET.fromstring(tgt_data)
    ns_prefix = get_ns_prefix(tgt_root)

    # 1. Index limits (llimit, ulimit) strictly from target by 'name'
    logger.info("Extracting llimit and ulimit from HAnimGimbalJointController...")
    saved_limits = {}
    for elem in tgt_root.iter():
        if local_tag(elem) == "HAnimJoint" and "USE" not in elem.attrib:
            name = get_hanim_name(elem)
            if name:
                limits = {}
                if "llimit" in elem.attrib:
                    limits["llimit"] = elem.attrib["llimit"]
                if "ulimit" in elem.attrib:
                    limits["ulimit"] = elem.attrib["ulimit"]
                if limits:
                    saved_limits[name] = limits

    logger.info("Found %d joints with limits in target", len(saved_limits))

    # 2. Index joints & segments by 'name'
    tgt_joints = index_by_name(tgt_root, {"HAnimJoint"})
    tgt_segments = index_by_name(tgt_root, {"HAnimSegment"})

    src_humanoid = next((e for e in src_root.iter() if local_tag(e) == "HAnimHumanoid"), None)
    tgt_humanoid = next((e for e in tgt_root.iter() if local_tag(e) == "HAnimHumanoid"), None)

    if src_humanoid is None or tgt_humanoid is None:
        logger.error("Could not locate <HAnimHumanoid> in one or both files!")
        return

    # 3. Perform top-down merge by 'name' attribute
    logger.info("Merging HAnimJoints and HAnimSegments by 'name'...")
    stats = {"joints_added": 0, "segments_added": 0}
    graft_skeleton(src_humanoid, tgt_humanoid, tgt_joints, tgt_segments, ns_prefix, stats)
    logger.info("Skeleton merge complete: %d joints added, %d segments added",
                stats["joints_added"], stats["segments_added"])

    # 4. Re-apply llimit and ulimit from HAnimGimbalJointController
    logger.info("Re-applying target limits to joints...")
    for name, limits in saved_limits.items():
        if name in tgt_joints:
            for limit_attr in ("llimit", "ulimit"):
                if limit_attr in limits:
                    tgt_joints[name].attrib[limit_attr] = limits[limit_attr]

    # 5. Enforce preferred 'hanim_' prefix on DEF attributes and build rename map
    logger.info("Enforcing 'hanim_' prefix on all DEF attributes...")
    def_rename_map = {}
    for elem in tgt_root.iter():
        tag = local_tag(elem)
        if tag in ("HAnimJoint", "HAnimSegment", "HAnimSite") and "USE" not in elem.attrib:
            name = get_hanim_name(elem)
            old_def = elem.attrib.get("DEF")
            preferred_def = f"hanim_{name}" if name else (
                old_def if old_def and old_def.startswith("hanim_") else f"hanim_{old_def}"
            )

            if preferred_def:
                if old_def and old_def != preferred_def:
                    def_rename_map[old_def] = preferred_def
                elem.attrib["DEF"] = preferred_def

    logger.info("Renamed %d DEF attributes to match 'hanim_' convention", len(def_rename_map))

    # 6. Synchronize USE references with updated DEF names
    logger.info("Synchronizing USE references...")
    existing_joint_uses = set()
    existing_segment_uses = set()

    for child in list(tgt_humanoid):
        tag = local_tag(child)
        if tag in ("HAnimJoint", "HAnimSegment") and "USE" in child.attrib:
            old_use = child.attrib["USE"]
            new_use = def_rename_map.get(old_use, old_use)
            child.attrib["USE"] = new_use
            if tag == "HAnimJoint":
                existing_joint_uses.add(new_use)
            else:
                existing_segment_uses.add(new_use)

    # Add missing USE reference nodes to HAnimHumanoid
    for name, elem in tgt_joints.items():
        def_val = elem.attrib.get("DEF", f"hanim_{name}")
        if def_val not in existing_joint_uses:
            tgt_humanoid.append(ET.Element(f"{ns_prefix}HAnimJoint", attrib={
                "USE": def_val,
                "containerField": "joints"
            }))
            existing_joint_uses.add(def_val)

    for name, elem in tgt_segments.items():
        def_val = elem.attrib.get("DEF", f"hanim_{name}")
        if def_val not in existing_segment_uses:
            tgt_humanoid.append(ET.Element(f"{ns_prefix}HAnimSegment", attrib={
                "USE": def_val,
                "containerField": "segments"
            }))
            existing_segment_uses.add(def_val)

    # 7. Maintain Scripts and update ROUTEs
    logger.info("Synchronizing ROUTE and Script connections...")
    route_count = 0
    script_count = 0
    for elem in tgt_root.iter():
        tag = local_tag(elem)
        if tag == "ROUTE":
            route_count += 1
            from_node = elem.attrib.get("fromNode")
            to_node = elem.attrib.get("toNode")
            if from_node in def_rename_map:
                elem.attrib["fromNode"] = def_rename_map[from_node]
            if to_node in def_rename_map:
                elem.attrib["toNode"] = def_rename_map[to_node]
        elif tag == "Script":
            script_count += 1

    logger.info("Maintained %d Script(s) and synchronized %d ROUTE(s)", script_count, route_count)

    # 8. Serialize and output
    logger.info("Writing updated file to %s...", OUTPUT_FILE)
    ET.indent(tgt_root, space="  ")
    out_xml = ET.tostring(tgt_root, encoding="utf-8", xml_declaration=True).decode("utf-8")

    doctype_match = re.search(r'(<!DOCTYPE\s+X3D[^>]*>)', tgt_data.decode("utf-8", errors="ignore"))
    if doctype_match:
        out_xml = re.sub(r'(\?>)', r'\1\n' + doctype_match.group(1), out_xml, count=1)

    with open(OUTPUT_FILE, "w", encoding="utf-8") as f:
        f.write(out_xml)

    logger.info("Successfully finished merge into %s", OUTPUT_FILE)

if __name__ == "__main__":
    main()
