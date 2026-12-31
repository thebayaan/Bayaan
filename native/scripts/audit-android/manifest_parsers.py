# @ai-generated
"""Reads an Android manifest from source XML, aapt2 output, binary XML or protobuf into one model."""

from __future__ import annotations

import dataclasses
import re
import struct
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Any

from constants import EXPECTED_NAMESPACE

# ---------------------------------------------------------------------------
# Unified Manifest Model (Source XML, AAPT2 xmltree, AXML, AAB Protobuf XML)
# ---------------------------------------------------------------------------

@dataclasses.dataclass
class XmlNodeModel:
    tag: str
    attrs: dict[str, Any] = dataclasses.field(default_factory=dict)
    children: list["XmlNodeModel"] = dataclasses.field(default_factory=list)


@dataclasses.dataclass
class ComponentRecord:
    kind: str
    name: str
    exported: bool | None = None
    authorities: str | None = None
    foreground_service_type: str | None = None
    actions: set[str] = dataclasses.field(default_factory=set)
    categories: set[str] = dataclasses.field(default_factory=set)
    schemes: set[str] = dataclasses.field(default_factory=set)
    hosts: set[str] = dataclasses.field(default_factory=set)
    mime_types: set[str] = dataclasses.field(default_factory=set)
    meta_data: dict[str, str] = dataclasses.field(default_factory=dict)


@dataclasses.dataclass
class ManifestInfo:
    source_kind: str
    package_name: str | None = None
    version_code: int | None = None
    version_name: str | None = None
    min_sdk: int | None = None
    target_sdk: int | None = None
    permissions: set[str] = dataclasses.field(default_factory=set)
    application_name: str | None = None
    debuggable: bool | None = None
    profileable: bool = False
    uses_cleartext_traffic: bool | None = None
    supports_rtl: bool | None = None
    locale_config: str | None = None
    app_meta_data: dict[str, str] = dataclasses.field(default_factory=dict)
    components: list[ComponentRecord] = dataclasses.field(default_factory=list)


def normalize_component_name(raw_name: str, namespace: str = EXPECTED_NAMESPACE) -> str:
    name = raw_name.strip()
    if not name:
        return name
    if name.startswith("."):
        return f"{namespace}{name}"
    if "." not in name:
        return f"{namespace}.{name}"
    return name


def _coerce_bool(val: Any) -> bool | None:
    if isinstance(val, bool):
        return val
    if isinstance(val, int):
        return val != 0
    if isinstance(val, str):
        low = val.strip().lower()
        if low in ("true", "1", "0xffffffff", "-1"):
            return True
        if low in ("false", "0", "0x0", "0x00000000"):
            return False
    return None


def _coerce_int(val: Any) -> int | None:
    if isinstance(val, bool):
        return int(val)
    if isinstance(val, int):
        return val
    if isinstance(val, str):
        try:
            return int(val.strip(), 0)
        except ValueError:
            return None
    return None


def _extract_manifest_info(root: XmlNodeModel, source_kind: str) -> ManifestInfo:
    info = ManifestInfo(source_kind=source_kind)
    manifest_node = root if root.tag == "manifest" else next((c for c in root.children if c.tag == "manifest"), None)
    if manifest_node is None:
        return info

    if "package" in manifest_node.attrs:
        info.package_name = str(manifest_node.attrs["package"])
    if "versionCode" in manifest_node.attrs:
        info.version_code = _coerce_int(manifest_node.attrs["versionCode"])
    if "versionName" in manifest_node.attrs:
        info.version_name = str(manifest_node.attrs["versionName"])

    for child in manifest_node.children:
        if child.tag == "uses-sdk":
            if "minSdkVersion" in child.attrs:
                info.min_sdk = _coerce_int(child.attrs["minSdkVersion"])
            if "targetSdkVersion" in child.attrs:
                info.target_sdk = _coerce_int(child.attrs["targetSdkVersion"])
        elif child.tag in ("uses-permission", "uses-permission-sdk-23"):
            perm = child.attrs.get("name")
            if perm:
                info.permissions.add(str(perm))
        elif child.tag == "application":
            if "name" in child.attrs:
                info.application_name = normalize_component_name(str(child.attrs["name"]))
            if "debuggable" in child.attrs:
                info.debuggable = _coerce_bool(child.attrs["debuggable"])
            if "usesCleartextTraffic" in child.attrs:
                info.uses_cleartext_traffic = _coerce_bool(child.attrs["usesCleartextTraffic"])
            if "supportsRtl" in child.attrs:
                info.supports_rtl = _coerce_bool(child.attrs["supportsRtl"])
            if "localeConfig" in child.attrs:
                info.locale_config = str(child.attrs["localeConfig"])

            for app_child in child.children:
                if app_child.tag == "profileable":
                    info.profileable = True
                elif app_child.tag == "meta-data":
                    m_name = app_child.attrs.get("name")
                    m_val = app_child.attrs.get("value", app_child.attrs.get("resource", ""))
                    if m_name:
                        info.app_meta_data[str(m_name)] = str(m_val)
                elif app_child.tag in ("receiver", "activity", "activity-alias", "service", "provider"):
                    comp_name = app_child.attrs.get("name")
                    if not comp_name:
                        continue
                    rec = ComponentRecord(
                        kind=app_child.tag,
                        name=normalize_component_name(str(comp_name)),
                        exported=_coerce_bool(app_child.attrs["exported"]) if "exported" in app_child.attrs else None,
                        authorities=str(app_child.attrs["authorities"]) if "authorities" in app_child.attrs else None,
                        foreground_service_type=str(app_child.attrs["foregroundServiceType"])
                        if "foregroundServiceType" in app_child.attrs
                        else None,
                    )
                    for sub in app_child.children:
                        if sub.tag == "meta-data":
                            mn = sub.attrs.get("name")
                            mv = sub.attrs.get("value", sub.attrs.get("resource", ""))
                            if mn:
                                rec.meta_data[str(mn)] = str(mv)
                        elif sub.tag == "intent-filter":
                            for flt in sub.children:
                                if flt.tag == "action" and "name" in flt.attrs:
                                    rec.actions.add(str(flt.attrs["name"]))
                                elif flt.tag == "category" and "name" in flt.attrs:
                                    rec.categories.add(str(flt.attrs["name"]))
                                elif flt.tag == "data":
                                    if "scheme" in flt.attrs:
                                        rec.schemes.add(str(flt.attrs["scheme"]))
                                    if "host" in flt.attrs:
                                        rec.hosts.add(str(flt.attrs["host"]))
                                    if "mimeType" in flt.attrs:
                                        rec.mime_types.add(str(flt.attrs["mimeType"]))
                    info.components.append(rec)

    return info


def parse_source_xml_manifest(xml_path: Path) -> ManifestInfo:
    et_root = ET.parse(xml_path).getroot()

    def convert(elem: ET.Element) -> XmlNodeModel:
        tag = elem.tag.split("}", 1)[-1]
        attrs = {k.split("}", 1)[-1]: v for k, v in elem.attrib.items()}
        return XmlNodeModel(tag=tag, attrs=attrs, children=[convert(c) for c in elem])

    return _extract_manifest_info(convert(et_root), "source_xml")


def parse_aapt2_xmltree(xmltree_text: str) -> ManifestInfo:
    stack: list[tuple[int, XmlNodeModel]] = []
    root_nodes: list[XmlNodeModel] = []
    elem_re = re.compile(r"^(\s*)E:\s+([^\s(]+)")
    attr_re = re.compile(r"^(\s*)A:\s+(?:[^:=\s]+:)*([^\s(=]+)(?:\([^)]*\))?=(.*)$")

    for line in xmltree_text.splitlines():
        m_e = elem_re.match(line)
        if m_e:
            indent = len(m_e.group(1))
            tag = m_e.group(2).split(":")[-1]
            node = XmlNodeModel(tag=tag)
            while stack and stack[-1][0] >= indent:
                stack.pop()
            if stack:
                stack[-1][1].children.append(node)
            else:
                root_nodes.append(node)
            stack.append((indent, node))
            continue

        m_a = attr_re.match(line)
        if m_a and stack:
            attr_name = m_a.group(2)
            raw_val = m_a.group(3).strip()
            clean_val = re.sub(r"\s+\(Raw:.*\)$", "", raw_val).strip()
            parsed_val: Any = clean_val
            m_quoted = re.match(r'^"((?:[^"\\]|\\.)*)"', raw_val)
            m_typed = re.match(r"^\(type 0x([0-9a-fA-F]+)\)0x([0-9a-fA-F]+)$", clean_val)
            if m_quoted:
                parsed_val = m_quoted.group(1)
            elif m_typed:
                t_code = int(m_typed.group(1), 16)
                v_num = int(m_typed.group(2), 16)
                if t_code == 0x12:
                    parsed_val = v_num != 0
                elif t_code in (0x10, 0x11):
                    parsed_val = v_num - 0x100000000 if (t_code == 0x10 and v_num >= 0x80000000) else v_num
                else:
                    parsed_val = clean_val
            elif clean_val.lower() in ("true", "false"):
                parsed_val = clean_val.lower() == "true"
            elif re.match(r"^-?\d+$", clean_val):
                parsed_val = int(clean_val, 10)
            elif re.match(r"^0x[0-9a-fA-F]+$", clean_val):
                parsed_val = int(clean_val, 16)
            stack[-1][1].attrs[attr_name] = parsed_val

    return _extract_manifest_info(XmlNodeModel(tag="__root__", children=root_nodes), "apk_aapt2")


def _parse_axml_string_pool(data: bytes, chunk_start: int, header_size: int) -> list[str]:
    string_count, _style_count, flags, strings_start, _styles_start = struct.unpack_from(
        "<IIIII", data, chunk_start + 8
    )
    is_utf8 = bool(flags & 0x100)
    offsets_base = chunk_start + header_size
    pool_base = chunk_start + strings_start
    strings: list[str] = []
    for i in range(string_count):
        (rel_off,) = struct.unpack_from("<I", data, offsets_base + i * 4)
        pos = pool_base + rel_off
        if is_utf8:
            b0 = data[pos]
            pos += 2 if (b0 & 0x80) else 1
            b1 = data[pos]
            if b1 & 0x80:
                byte_len = ((b1 & 0x7F) << 8) | data[pos + 1]
                pos += 2
            else:
                byte_len = b1
                pos += 1
            strings.append(data[pos : pos + byte_len].decode("utf-8", errors="replace"))
        else:
            (u0,) = struct.unpack_from("<H", data, pos)
            if u0 & 0x8000:
                (u1,) = struct.unpack_from("<H", data, pos + 2)
                char_len = ((u0 & 0x7FFF) << 16) | u1
                pos += 4
            else:
                char_len = u0
                pos += 2
            strings.append(data[pos : pos + char_len * 2].decode("utf-16le", errors="replace"))
    return strings


AXML_ANDROID_ATTR_ID_NAMES: dict[int, str] = {
    0x01010003: "name",
    0x0101000F: "debuggable",
    0x01010010: "exported",
    0x01010018: "authorities",
    0x01010024: "value",
    0x01010025: "resource",
    0x01010026: "mimeType",
    0x01010027: "scheme",
    0x01010028: "host",
    0x0101020C: "minSdkVersion",
    0x0101021B: "versionCode",
    0x0101021C: "versionName",
    0x01010270: "targetSdkVersion",
    0x010103AF: "supportsRtl",
    0x010104EC: "usesCleartextTraffic",
    0x01010599: "foregroundServiceType",
    0x0101065B: "localeConfig",
}


def parse_apk_axml_manifest(data: bytes) -> ManifestInfo:
    if len(data) < 8:
        raise ValueError("Truncated AXML manifest")
    root_type, root_hdr, root_size = struct.unpack_from("<HHI", data, 0)
    if root_type != 0x0003:
        raise ValueError(f"Expected RES_XML_TYPE (0x0003), got 0x{root_type:04x}")

    strings: list[str] = []
    res_map: list[int] = []
    stack: list[XmlNodeModel] = []
    top_nodes: list[XmlNodeModel] = []

    def get_str(idx: int) -> str:
        return strings[idx] if 0 <= idx < len(strings) else ""

    def get_attr_name(idx: int) -> str:
        s = get_str(idx)
        if s:
            return s
        if 0 <= idx < len(res_map):
            return AXML_ANDROID_ATTR_ID_NAMES.get(res_map[idx], "")
        return ""

    pos = root_hdr
    limit = min(root_size, len(data))
    while pos + 8 <= limit:
        c_type, c_hdr, c_size = struct.unpack_from("<HHI", data, pos)
        if c_size < 8 or pos + c_size > limit:
            break
        if c_type == 0x0001:
            strings = _parse_axml_string_pool(data, pos, c_hdr)
        elif c_type == 0x0180:
            count = (c_size - c_hdr) // 4
            res_map = list(struct.unpack_from(f"<{count}I", data, pos + c_hdr))
        elif c_type == 0x0102:
            ext_off = pos + c_hdr
            _ns_idx, name_idx, attr_start, attr_size, attr_count, _, _, _ = struct.unpack_from(
                "<iiHHHHHH", data, ext_off
            )
            node = XmlNodeModel(tag=get_str(name_idx))
            a_off = ext_off + attr_start
            for _ in range(attr_count):
                if a_off + 20 > pos + c_size:
                    break
                _a_ns, a_name, a_raw, _v_sz, _v_res0, v_type, v_data = struct.unpack_from(
                    "<iiiHBBI", data, a_off
                )
                a_off += attr_size
                attr_key = get_attr_name(a_name)
                if not attr_key:
                    continue
                if v_type == 0x03:
                    attr_val: Any = get_str(v_data) if v_data < len(strings) else get_str(a_raw)
                elif v_type == 0x10:
                    attr_val = v_data - 0x100000000 if v_data >= 0x80000000 else v_data
                elif v_type == 0x11:
                    attr_val = v_data
                elif v_type == 0x12:
                    attr_val = v_data != 0
                elif v_type == 0x01:
                    attr_val = f"@0x{v_data:08x}"
                elif a_raw >= 0:
                    attr_val = get_str(a_raw)
                else:
                    attr_val = v_data
                node.attrs[attr_key] = attr_val
            if stack:
                stack[-1].children.append(node)
            else:
                top_nodes.append(node)
            stack.append(node)
        elif c_type == 0x0103 and stack:
            stack.pop()
        pos += c_size

    return _extract_manifest_info(XmlNodeModel(tag="__root__", children=top_nodes), "apk_axml")


def _pb_read_varint(buf: bytes, pos: int) -> tuple[int, int]:
    result = 0
    shift = 0
    while pos < len(buf):
        b = buf[pos]
        pos += 1
        result |= (b & 0x7F) << shift
        if (b & 0x80) == 0:
            return result, pos
        shift += 7
    raise ValueError("Truncated protobuf varint")


def _pb_iter_fields(buf: bytes) -> list[tuple[int, int, Any]]:
    fields: list[tuple[int, int, Any]] = []
    pos = 0
    end = len(buf)
    while pos < end:
        tag, pos = _pb_read_varint(buf, pos)
        field_num = tag >> 3
        wire_type = tag & 0x07
        if wire_type == 0:
            val, pos = _pb_read_varint(buf, pos)
            fields.append((field_num, wire_type, val))
        elif wire_type == 1:
            if pos + 8 > end:
                raise ValueError("Truncated protobuf fixed64")
            fields.append((field_num, wire_type, buf[pos : pos + 8]))
            pos += 8
        elif wire_type == 2:
            length, pos = _pb_read_varint(buf, pos)
            if pos + length > end:
                raise ValueError("Truncated protobuf length-delimited field")
            fields.append((field_num, wire_type, buf[pos : pos + length]))
            pos += length
        elif wire_type == 5:
            if pos + 4 > end:
                raise ValueError("Truncated protobuf fixed32")
            fields.append((field_num, wire_type, buf[pos : pos + 4]))
            pos += 4
        else:
            raise ValueError(f"Unsupported protobuf wire type {wire_type}")
    return fields


def _pb_decode_primitive(buf: bytes) -> Any:
    for fnum, wtype, val in _pb_iter_fields(buf):
        if fnum == 6 and wtype == 0:  # int32 int_decimal_value
            return val - (1 << 64) if val >= (1 << 63) else (val - (1 << 32) if val >= (1 << 31) else val)
        if fnum == 7 and wtype == 0:  # uint32 int_hexadecimal_value
            return val
        if fnum == 8 and wtype == 0:  # bool boolean_value
            return val != 0
    return None


def _pb_decode_item(buf: bytes) -> Any:
    """Decode aapt.pb.Item (AOSP frameworks/base/tools/aapt2/Resources.proto).

    oneof value {
      Reference ref = 1;
      String str = 2;
      RawString raw_str = 3;
      StyledString styled_str = 4;
      FileReference file = 5;
      Id id = 6;
      Primitive prim = 7;
    }
    """
    for fnum, wtype, val in _pb_iter_fields(buf):
        if fnum == 1 and wtype == 2:
            ref_id: int | None = None
            ref_name: str | None = None
            for rf, rw, rv in _pb_iter_fields(val):
                if rf == 2 and rw == 0:
                    ref_id = rv
                elif rf == 3 and rw == 2:
                    ref_name = rv.decode("utf-8", errors="replace")
            if ref_name:
                return f"@{ref_name}"
            if ref_id is not None:
                return f"@0x{ref_id:08x}"
        elif fnum in (2, 3) and wtype == 2:
            for sf, sw, sv in _pb_iter_fields(val):
                if sf == 1 and sw == 2:
                    return sv.decode("utf-8", errors="replace")
        elif fnum == 7 and wtype == 2:  # Primitive prim = 7
            return _pb_decode_primitive(val)
    return None


def _pb_decode_xml_element(buf: bytes) -> XmlNodeModel:
    tag = ""
    attrs: dict[str, Any] = {}
    children: list[XmlNodeModel] = []
    for fnum, wtype, val in _pb_iter_fields(buf):
        if fnum == 3 and wtype == 2:
            tag = val.decode("utf-8", errors="replace")
        elif fnum == 4 and wtype == 2:
            a_name = ""
            a_str: str | None = None
            a_compiled: Any = None
            for af, aw, av in _pb_iter_fields(val):
                if af == 2 and aw == 2:
                    a_name = av.decode("utf-8", errors="replace")
                elif af == 3 and aw == 2:
                    a_str = av.decode("utf-8", errors="replace")
                elif af == 6 and aw == 2:
                    a_compiled = _pb_decode_item(av)
            if a_name:
                if a_compiled is not None:
                    attrs[a_name] = a_compiled
                elif a_str is not None:
                    attrs[a_name] = a_str
        elif fnum == 5 and wtype == 2:
            child_node = _pb_decode_xml_node(val)
            if child_node is not None:
                children.append(child_node)
    return XmlNodeModel(tag=tag, attrs=attrs, children=children)


def _pb_decode_xml_node(buf: bytes) -> XmlNodeModel | None:
    for fnum, wtype, val in _pb_iter_fields(buf):
        if fnum == 1 and wtype == 2:
            return _pb_decode_xml_element(val)
    return None


def parse_aab_proto_manifest(data: bytes) -> ManifestInfo:
    root = _pb_decode_xml_node(data)
    if root is None:
        raise ValueError("AAB base/manifest/AndroidManifest.xml did not contain an XmlElement")
    return _extract_manifest_info(root, "aab_proto")
