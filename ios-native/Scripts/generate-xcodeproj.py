#!/usr/bin/env python3
"""Deterministically generate ios-native/SubsTrackerNative.xcodeproj and shared scheme.

Re-run whenever Swift source files or resources are added/removed under ios-native/.
Zero external dependencies (stdlib only). Produces clean UTF-8 LF files.
"""

from __future__ import annotations

import hashlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROJ_DIR = ROOT / "SubsTrackerNative.xcodeproj"
SCHEME_DIR = PROJ_DIR / "xcshareddata" / "xcschemes"


def uid(key: str) -> str:
    return hashlib.sha1(key.encode("utf-8")).hexdigest()[:24].upper()


def rel_from_root(path: Path) -> str:
    return path.relative_to(ROOT).as_posix()


def collect_swift(subdir: str) -> list[str]:
    base = ROOT / subdir
    if not base.exists():
        return []
    return sorted(rel_from_root(p) for p in base.rglob("*.swift"))


def file_type_for(path: str) -> str:
    ext = Path(path).suffix
    return {
        ".swift": "sourcecode.swift",
        ".plist": "text.plist.xml",
        ".xcconfig": "text.xcconfig",
        ".xcassets": "folder.assetcatalog",
        ".xcstrings": "text.json.xcstrings",
        ".xcprivacy": "text.xml",
        ".entitlements": "text.plist.entitlements",
    }.get(ext, "text")


def q(value: str) -> str:
    if value and all(c.isalnum() or c in "_./-" for c in value):
        return value
    escaped = value.replace("\\", "\\\\").replace('"', '\\"')
    return f'"{escaped}"'


def read_deployment_target() -> str:
    base_cfg = ROOT / "Config" / "Base.xcconfig"
    for line in base_cfg.read_text(encoding="utf-8").splitlines():
        stripped = line.strip()
        if stripped.startswith("IPHONEOS_DEPLOYMENT_TARGET"):
            _, val = stripped.split("=", 1)
            target = val.strip()
            if target:
                return target
    raise SystemExit(f"IPHONEOS_DEPLOYMENT_TARGET not found in {base_cfg}")


def build_pbxproj() -> str:
    deployment_target = read_deployment_target()
    shared_swift = collect_swift("Shared")
    core_swift = collect_swift("Core")
    app_swift = collect_swift("App")
    widget_swift = collect_swift("Widget")
    tests_swift = collect_swift("Tests")
    uitests_swift = collect_swift("UITests")

    config_files = [
        "Config/Base.xcconfig",
        "Config/Preview.xcconfig",
        "Config/Release.xcconfig",
        "Config/App-Info.plist",
        "Config/Widget-Info.plist",
        "Config/App.entitlements",
        "Config/Widget.entitlements",
    ]
    app_resources = [
        "App/Resources/Assets.xcassets",
        "App/Resources/Localizable.xcstrings",
        "App/Resources/PrivacyInfo.xcprivacy",
    ]
    test_folder_resources = ["Tests/Fixtures"]

    all_file_refs: dict[str, tuple[str, str, str | None]] = {}

    def register_file(path: str, explicit_type: str | None = None) -> str:
        fid = uid(f"FREF:{path}")
        name = Path(path).name
        ftype = explicit_type or file_type_for(path)
        all_file_refs[fid] = (path, ftype, name)
        return fid

    def register_folder(path: str) -> str:
        fid = uid(f"FREF:{path}")
        all_file_refs[fid] = (path, "folder", Path(path).name)
        return fid

    shared_fids = [register_file(p) for p in shared_swift]
    core_fids = [register_file(p) for p in core_swift]
    app_fids = [register_file(p) for p in app_swift]
    widget_fids = [register_file(p) for p in widget_swift]
    tests_fids = [register_file(p) for p in tests_swift]
    uitests_fids = [register_file(p) for p in uitests_swift]
    config_fids = {p: register_file(p) for p in config_files}
    app_res_fids = [register_file(p) for p in app_resources]
    fixture_fid = register_folder("Tests/Fixtures")

    # Product references
    prod_shared = uid("PROD:SubsTrackerShared.framework")
    prod_core = uid("PROD:SubsTrackerCore.framework")
    prod_app = uid("PROD:SubsTrackerNative.app")
    prod_widget = uid("PROD:SubsTrackerNativeWidget.appex")
    prod_tests = uid("PROD:SubsTrackerNativeTests.xctest")
    prod_uitests = uid("PROD:SubsTrackerNativeUITests.xctest")

    sys_fw_widgetkit = uid("SYSFW:WidgetKit.framework")
    sys_fw_swiftui = uid("SYSFW:SwiftUI.framework")

    # Build files
    build_files: list[tuple[str, str, str, str | None]] = []

    def add_bf(tag: str, fref: str, name: str, settings: str | None = None) -> str:
        bfid = uid(f"BF:{tag}:{fref}")
        build_files.append((bfid, fref, name, settings))
        return bfid

    shared_src_bfs = [add_bf("shared-src", fid, Path(p).name) for fid, p in zip(shared_fids, shared_swift)]
    core_src_bfs = [add_bf("core-src", fid, Path(p).name) for fid, p in zip(core_fids, core_swift)]
    app_src_bfs = [add_bf("app-src", fid, Path(p).name) for fid, p in zip(app_fids, app_swift)]
    app_res_bfs = [add_bf("app-res", fid, Path(p).name) for fid, p in zip(app_res_fids, app_resources)]
    widget_src_bfs = [add_bf("widget-src", fid, Path(p).name) for fid, p in zip(widget_fids, widget_swift)]
    tests_src_bfs = [add_bf("tests-src", fid, Path(p).name) for fid, p in zip(tests_fids, tests_swift)]
    tests_res_bfs = [add_bf("tests-res", fixture_fid, "Fixtures")]
    uitests_src_bfs = [add_bf("uitests-src", fid, Path(p).name) for fid, p in zip(uitests_fids, uitests_swift)]

    # Also compile App routing/projection files into Tests? Wait — better: move shared App-level testable types
    # (DeepLinkParser, PendingIntentQueue, ListProjectionCache, BootstrapStore, SubscriptionStore) into SubsTrackerCore!
    # Keep generate-xcodeproj.py pure and clean.
    core_link_shared = add_bf("core-link", prod_shared, "SubsTrackerShared.framework")
    app_link_shared = add_bf("app-link", prod_shared, "SubsTrackerShared.framework")
    app_link_core = add_bf("app-link", prod_core, "SubsTrackerCore.framework")
    app_embed_shared = add_bf("app-embed", prod_shared, "SubsTrackerShared.framework", "ATTRIBUTES = (CodeSignOnCopy, RemoveHeadersOnCopy, );")
    app_embed_core = add_bf("app-embed", prod_core, "SubsTrackerCore.framework", "ATTRIBUTES = (CodeSignOnCopy, RemoveHeadersOnCopy, );")
    app_embed_widget = add_bf("app-embed", prod_widget, "SubsTrackerNativeWidget.appex", "ATTRIBUTES = (RemoveHeadersOnCopy, );")
    widget_link_shared = add_bf("widget-link", prod_shared, "SubsTrackerShared.framework")
    widget_link_wk = add_bf("widget-link", sys_fw_widgetkit, "WidgetKit.framework")
    widget_link_sui = add_bf("widget-link", sys_fw_swiftui, "SwiftUI.framework")
    tests_link_shared = add_bf("tests-link", prod_shared, "SubsTrackerShared.framework")
    tests_link_core = add_bf("tests-link", prod_core, "SubsTrackerCore.framework")

    # Targets
    t_shared = uid("TGT:SubsTrackerShared")
    t_core = uid("TGT:SubsTrackerCore")
    t_app = uid("TGT:SubsTrackerNative")
    t_widget = uid("TGT:SubsTrackerNativeWidget")
    t_tests = uid("TGT:SubsTrackerNativeTests")
    t_uitests = uid("TGT:SubsTrackerNativeUITests")
    proj_uid = uid("PROJECT:SubsTrackerNative")

    # Dependencies
    def dep_block(owner: str, target_id: str, name: str) -> tuple[str, str]:
        proxy = uid(f"PROXY:{owner}:{target_id}")
        dep = uid(f"DEP:{owner}:{target_id}")
        return proxy, dep

    p_c_s, d_c_s = dep_block(t_core, t_shared, "SubsTrackerShared")
    p_a_s, d_a_s = dep_block(t_app, t_shared, "SubsTrackerShared")
    p_a_c, d_a_c = dep_block(t_app, t_core, "SubsTrackerCore")
    p_a_w, d_a_w = dep_block(t_app, t_widget, "SubsTrackerNativeWidget")
    p_w_s, d_w_s = dep_block(t_widget, t_shared, "SubsTrackerShared")
    p_t_a, d_t_a = dep_block(t_tests, t_app, "SubsTrackerNative")
    p_u_a, d_u_a = dep_block(t_uitests, t_app, "SubsTrackerNative")

    # Build phases helper
    def phase_id(kind: str, owner: str) -> str:
        return uid(f"PHASE:{kind}:{owner}")

    def cfg_id(owner: str, name: str) -> str:
        return uid(f"CFG:{owner}:{name}")

    def cfglist_id(owner: str) -> str:
        return uid(f"CFGLIST:{owner}")

    lines: list[str] = [
        "// !$*UTF8*$!",
        "{",
        "\tarchiveVersion = 1;",
        "\tclasses = {};",
        "\tobjectVersion = 56;",
        "\tobjects = {",
        "",
        "/* Begin PBXBuildFile section */",
    ]
    for bfid, fref, name, settings in build_files:
        extra = f" settings = {{ {settings} }};" if settings else ""
        lines.append(f"\t\t{bfid} /* {name} */ = {{isa = PBXBuildFile; fileRef = {fref} /* {name} */;{extra} }};")
    lines.append("/* End PBXBuildFile section */")
    lines.append("")

    # ContainerItemProxy
    lines.append("/* Begin PBXContainerItemProxy section */")
    for proxy, target_id, name in [
        (p_c_s, t_shared, "SubsTrackerShared"),
        (p_a_s, t_shared, "SubsTrackerShared"),
        (p_a_c, t_core, "SubsTrackerCore"),
        (p_a_w, t_widget, "SubsTrackerNativeWidget"),
        (p_w_s, t_shared, "SubsTrackerShared"),
        (p_t_a, t_app, "SubsTrackerNative"),
        (p_u_a, t_app, "SubsTrackerNative"),
    ]:
        lines.append(f"\t\t{proxy} /* PBXContainerItemProxy */ = {{")
        lines.append("\t\t\tisa = PBXContainerItemProxy;")
        lines.append(f"\t\t\tcontainerPortal = {proj_uid} /* Project object */;")
        lines.append("\t\t\tproxyType = 1;")
        lines.append(f"\t\t\tremoteGlobalIDString = {target_id};")
        lines.append(f"\t\t\tremoteInfo = {name};")
        lines.append("\t\t};")
    lines.append("/* End PBXContainerItemProxy section */")
    lines.append("")

    # CopyFiles phases (Embed Frameworks / Embed Foundation Extensions)
    cf_app_fw = phase_id("EMBEDFW", t_app)
    cf_app_ext = phase_id("EMBEDEXT", t_app)
    lines.append("/* Begin PBXCopyFilesBuildPhase section */")
    lines.append(f"\t\t{cf_app_fw} /* Embed Frameworks */ = {{")
    lines.append("\t\t\tisa = PBXCopyFilesBuildPhase;")
    lines.append("\t\t\tbuildActionMask = 2147483647;")
    lines.append("\t\t\tdstPath = \"\";")
    lines.append("\t\t\tdstSubfolderSpec = 10;")
    lines.append("\t\t\tfiles = (")
    lines.append(f"\t\t\t\t{app_embed_shared} /* SubsTrackerShared.framework in Embed Frameworks */,")
    lines.append(f"\t\t\t\t{app_embed_core} /* SubsTrackerCore.framework in Embed Frameworks */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\tname = \"Embed Frameworks\";")
    lines.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    lines.append("\t\t};")
    lines.append(f"\t\t{cf_app_ext} /* Embed Foundation Extensions */ = {{")
    lines.append("\t\t\tisa = PBXCopyFilesBuildPhase;")
    lines.append("\t\t\tbuildActionMask = 2147483647;")
    lines.append("\t\t\tdstPath = \"\";")
    lines.append("\t\t\tdstSubfolderSpec = 13;")
    lines.append("\t\t\tfiles = (")
    lines.append(f"\t\t\t\t{app_embed_widget} /* SubsTrackerNativeWidget.appex in Embed Foundation Extensions */,")
    lines.append("\t\t\t);")
    lines.append("\t\t\tname = \"Embed Foundation Extensions\";")
    lines.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    lines.append("\t\t};")
    lines.append("/* End PBXCopyFilesBuildPhase section */")
    lines.append("")

    # FileReference section
    lines.append("/* Begin PBXFileReference section */")
    for fid, (path, ftype, name) in sorted(all_file_refs.items()):
        lines.append(
            f"\t\t{fid} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {ftype}; "
            f"name = {q(name or path)}; path = {q(path)}; sourceTree = \"<group>\"; }};"
        )
    for pfid, ptype, pname in [
        (prod_shared, "wrapper.framework", "SubsTrackerShared.framework"),
        (prod_core, "wrapper.framework", "SubsTrackerCore.framework"),
        (prod_app, "wrapper.application", "SubsTrackerNative.app"),
        (prod_widget, "wrapper.app-extension", "SubsTrackerNativeWidget.appex"),
        (prod_tests, "wrapper.cfbundle", "SubsTrackerNativeTests.xctest"),
        (prod_uitests, "wrapper.cfbundle", "SubsTrackerNativeUITests.xctest"),
    ]:
        lines.append(
            f"\t\t{pfid} /* {pname} */ = {{isa = PBXFileReference; explicitFileType = {ptype}; "
            f"includeInIndex = 0; path = {pname}; sourceTree = BUILT_PRODUCTS_DIR; }};"
        )
    for sfid, sname, spath in [
        (sys_fw_widgetkit, "WidgetKit.framework", "System/Library/Frameworks/WidgetKit.framework"),
        (sys_fw_swiftui, "SwiftUI.framework", "System/Library/Frameworks/SwiftUI.framework"),
    ]:
        lines.append(
            f"\t\t{sfid} /* {sname} */ = {{isa = PBXFileReference; lastKnownFileType = wrapper.framework; "
            f"name = {sname}; path = {spath}; sourceTree = SDKROOT; }};"
        )
    lines.append("/* End PBXFileReference section */")
    lines.append("")

    # Frameworks build phases
    lines.append("/* Begin PBXFrameworksBuildPhase section */")
    for owner, items in [
        (t_shared, []),
        (t_core, [core_link_shared]),
        (t_app, [app_link_shared, app_link_core]),
        (t_widget, [widget_link_shared, widget_link_wk, widget_link_sui]),
        (t_tests, [tests_link_shared, tests_link_core]),
        (t_uitests, []),
    ]:
        pid = phase_id("FW", owner)
        lines.append(f"\t\t{pid} /* Frameworks */ = {{")
        lines.append("\t\t\tisa = PBXFrameworksBuildPhase;")
        lines.append("\t\t\tbuildActionMask = 2147483647;")
        lines.append("\t\t\tfiles = (")
        for bfid in items:
            lines.append(f"\t\t\t\t{bfid},")
        lines.append("\t\t\t);")
        lines.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
        lines.append("\t\t};")
    lines.append("/* End PBXFrameworksBuildPhase section */")
    lines.append("")

    # Groups (flat logical groups referencing root-relative paths)
    g_root = uid("GRP:ROOT")
    g_config = uid("GRP:Config")
    g_shared = uid("GRP:Shared")
    g_core = uid("GRP:Core")
    g_app = uid("GRP:App")
    g_widget = uid("GRP:Widget")
    g_tests = uid("GRP:Tests")
    g_uitests = uid("GRP:UITests")
    g_products = uid("GRP:Products")
    g_frameworks = uid("GRP:Frameworks")

    def emit_group(gid: str, name: str, children: list[str]) -> None:
        lines.append(f"\t\t{gid} /* {name} */ = {{")
        lines.append("\t\t\tisa = PBXGroup;")
        lines.append("\t\t\tchildren = (")
        for cid in children:
            lines.append(f"\t\t\t\t{cid},")
        lines.append("\t\t\t);")
        lines.append(f"\t\t\tname = {q(name)};")
        lines.append("\t\t\tsourceTree = \"<group>\";")
        lines.append("\t\t};")

    lines.append("/* Begin PBXGroup section */")
    emit_group(g_root, "SubsTrackerNative", [g_config, g_shared, g_core, g_app, g_widget, g_tests, g_uitests, g_frameworks, g_products])
    emit_group(g_config, "Config", list(config_fids.values()))
    emit_group(g_shared, "Shared", shared_fids)
    emit_group(g_core, "Core", core_fids)
    emit_group(g_app, "App", app_fids + app_res_fids)
    emit_group(g_widget, "Widget", widget_fids)
    emit_group(g_tests, "Tests", tests_fids + [fixture_fid])
    emit_group(g_uitests, "UITests", uitests_fids)
    emit_group(g_frameworks, "Frameworks", [sys_fw_widgetkit, sys_fw_swiftui])
    emit_group(g_products, "Products", [prod_shared, prod_core, prod_app, prod_widget, prod_tests, prod_uitests])
    lines.append("/* End PBXGroup section */")
    lines.append("")

    # Native Targets
    lines.append("/* Begin PBXNativeTarget section */")
    target_defs = [
        (t_shared, "SubsTrackerShared", "com.apple.product-type.framework", prod_shared, [phase_id("SRC", t_shared), phase_id("FW", t_shared)], []),
        (t_core, "SubsTrackerCore", "com.apple.product-type.framework", prod_core, [phase_id("SRC", t_core), phase_id("FW", t_core)], [d_c_s]),
        (t_widget, "SubsTrackerNativeWidget", "com.apple.product-type.app-extension", prod_widget, [phase_id("SRC", t_widget), phase_id("FW", t_widget)], [d_w_s]),
        (t_app, "SubsTrackerNative", "com.apple.product-type.application", prod_app, [phase_id("SRC", t_app), phase_id("FW", t_app), phase_id("RES", t_app), cf_app_fw, cf_app_ext], [d_a_s, d_a_c, d_a_w]),
        (t_tests, "SubsTrackerNativeTests", "com.apple.product-type.bundle.unit-test", prod_tests, [phase_id("SRC", t_tests), phase_id("FW", t_tests), phase_id("RES", t_tests)], [d_t_a]),
        (t_uitests, "SubsTrackerNativeUITests", "com.apple.product-type.bundle.ui-testing", prod_uitests, [phase_id("SRC", t_uitests), phase_id("FW", t_uitests)], [d_u_a]),
    ]
    for tid, name, ptype, prod, phases, deps in target_defs:
        lines.append(f"\t\t{tid} /* {name} */ = {{")
        lines.append("\t\t\tisa = PBXNativeTarget;")
        lines.append(f"\t\t\tbuildConfigurationList = {cfglist_id(tid)} /* Build configuration list for PBXNativeTarget \"{name}\" */;")
        lines.append("\t\t\tbuildPhases = (")
        for ph in phases:
            lines.append(f"\t\t\t\t{ph},")
        lines.append("\t\t\t);")
        lines.append("\t\t\tbuildRules = ();")
        lines.append("\t\t\tdependencies = (")
        for dep in deps:
            lines.append(f"\t\t\t\t{dep},")
        lines.append("\t\t\t);")
        lines.append(f"\t\t\tname = {name};")
        lines.append(f"\t\t\tproductName = {name};")
        lines.append(f"\t\t\tproductReference = {prod};")
        lines.append(f"\t\t\tproductType = {q(ptype)};")
        lines.append("\t\t};")
    lines.append("/* End PBXNativeTarget section */")
    lines.append("")

    # Project object
    lines.append("/* Begin PBXProject section */")
    lines.append(f"\t\t{proj_uid} /* Project object */ = {{")
    lines.append("\t\t\tisa = PBXProject;")
    lines.append("\t\t\tattributes = {")
    lines.append("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
    lines.append("\t\t\t\tLastSwiftUpdateCheck = 2600;")
    lines.append("\t\t\t\tLastUpgradeCheck = 2600;")
    lines.append("\t\t\t\tTargetAttributes = {")
    lines.append(f"\t\t\t\t\t{t_tests} = {{ TestTargetID = {t_app}; }};")
    lines.append(f"\t\t\t\t\t{t_uitests} = {{ TestTargetID = {t_app}; }};")
    lines.append("\t\t\t\t};")
    lines.append("\t\t\t};")
    lines.append(f"\t\t\tbuildConfigurationList = {cfglist_id(proj_uid)};")
    lines.append("\t\t\tcompatibilityVersion = \"Xcode 15.0\";")
    lines.append("\t\t\tdevelopmentRegion = \"zh-Hans\";")
    lines.append("\t\t\thasScannedForEncodings = 0;")
    lines.append("\t\t\tknownRegions = (\"zh-Hans\", en, Base);")
    lines.append(f"\t\t\tmainGroup = {g_root};")
    lines.append(f"\t\t\tproductRefGroup = {g_products} /* Products */;")
    lines.append("\t\t\tprojectDirPath = \"\";")
    lines.append("\t\t\tprojectRoot = \"\";")
    lines.append("\t\t\ttargets = (")
    for tid, name, *_ in target_defs:
        lines.append(f"\t\t\t\t{tid} /* {name} */,")
    lines.append("\t\t\t);")
    lines.append("\t\t};")
    lines.append("/* End PBXProject section */")
    lines.append("")

    # Resources build phases
    lines.append("/* Begin PBXResourcesBuildPhase section */")
    for owner, items in [(t_app, app_res_bfs), (t_tests, tests_res_bfs)]:
        pid = phase_id("RES", owner)
        lines.append(f"\t\t{pid} /* Resources */ = {{")
        lines.append("\t\t\tisa = PBXResourcesBuildPhase;")
        lines.append("\t\t\tbuildActionMask = 2147483647;")
        lines.append("\t\t\tfiles = (")
        for bfid in items:
            lines.append(f"\t\t\t\t{bfid},")
        lines.append("\t\t\t);")
        lines.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
        lines.append("\t\t};")
    lines.append("/* End PBXResourcesBuildPhase section */")
    lines.append("")

    # Sources build phases
    lines.append("/* Begin PBXSourcesBuildPhase section */")
    for owner, items in [
        (t_shared, shared_src_bfs),
        (t_core, core_src_bfs),
        (t_widget, widget_src_bfs),
        (t_app, app_src_bfs),
        (t_tests, tests_src_bfs),
        (t_uitests, uitests_src_bfs),
    ]:
        pid = phase_id("SRC", owner)
        lines.append(f"\t\t{pid} /* Sources */ = {{")
        lines.append("\t\t\tisa = PBXSourcesBuildPhase;")
        lines.append("\t\t\tbuildActionMask = 2147483647;")
        lines.append("\t\t\tfiles = (")
        for bfid in items:
            lines.append(f"\t\t\t\t{bfid},")
        lines.append("\t\t\t);")
        lines.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
        lines.append("\t\t};")
    lines.append("/* End PBXSourcesBuildPhase section */")
    lines.append("")

    # TargetDependency section
    lines.append("/* Begin PBXTargetDependency section */")
    for proxy, dep, target_id, name in [
        (p_c_s, d_c_s, t_shared, "SubsTrackerShared"),
        (p_a_s, d_a_s, t_shared, "SubsTrackerShared"),
        (p_a_c, d_a_c, t_core, "SubsTrackerCore"),
        (p_a_w, d_a_w, t_widget, "SubsTrackerNativeWidget"),
        (p_w_s, d_w_s, t_shared, "SubsTrackerShared"),
        (p_t_a, d_t_a, t_app, "SubsTrackerNative"),
        (p_u_a, d_u_a, t_app, "SubsTrackerNative"),
    ]:
        lines.append(f"\t\t{dep} /* PBXTargetDependency */ = {{")
        lines.append("\t\t\tisa = PBXTargetDependency;")
        lines.append(f"\t\t\ttarget = {target_id} /* {name} */;")
        lines.append(f"\t\t\ttargetProxy = {proxy} /* PBXContainerItemProxy */;")
        lines.append("\t\t};")
    lines.append("/* End PBXTargetDependency section */")
    lines.append("")

    # Build configurations
    preview_ref = config_fids["Config/Preview.xcconfig"]
    release_ref = config_fids["Config/Release.xcconfig"]
    configs_spec = [
        ("Debug", preview_ref, {"SWIFT_OPTIMIZATION_LEVEL": "-Onone", "ENABLE_TESTABILITY": "YES", "DEBUG_INFORMATION_FORMAT": "dwarf", "ONLY_ACTIVE_ARCH": "YES", "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "$(inherited) DEBUG PREVIEW_BUILD"}),
        ("Preview", preview_ref, {"SWIFT_OPTIMIZATION_LEVEL": "-O", "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym", "VALIDATE_PRODUCT": "YES"}),
        ("Release", release_ref, {"SWIFT_OPTIMIZATION_LEVEL": "-O", "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym", "VALIDATE_PRODUCT": "YES"}),
    ]

    def emit_bc(owner: str, name: str, base_ref: str | None, settings: dict[str, str]) -> None:
        bcid = cfg_id(owner, name)
        lines.append(f"\t\t{bcid} /* {name} */ = {{")
        lines.append("\t\t\tisa = XCBuildConfiguration;")
        if base_ref:
            lines.append(f"\t\t\tbaseConfigurationReference = {base_ref};")
        lines.append("\t\t\tbuildSettings = {")
        for k, v in sorted(settings.items()):
            lines.append(f"\t\t\t\t{k} = {q(v)};")
        lines.append("\t\t\t};")
        lines.append(f"\t\t\tname = {name};")
        lines.append("\t\t};")

    lines.append("/* Begin XCBuildConfiguration section */")
    for cname, base_ref, extra in configs_spec:
        proj_s = {
            "SDKROOT": "iphoneos",
            "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator",
            "IPHONEOS_DEPLOYMENT_TARGET": deployment_target,
            "SWIFT_VERSION": "5.0",
            "CODE_SIGN_STYLE": "Automatic",
            "COPY_PHASE_STRIP": "NO",
        }
        proj_s.update(extra)
        emit_bc(proj_uid, cname, base_ref, proj_s)

        fw_common = {
            "CLANG_ENABLE_MODULES": "YES",
            "DEFINES_MODULE": "YES",
            "DYLIB_COMPATIBILITY_VERSION": "1",
            "DYLIB_CURRENT_VERSION": "1",
            "DYLIB_INSTALL_NAME_BASE": "@rpath",
            "GENERATE_INFOPLIST_FILE": "YES",
            "INSTALL_PATH": "$(LOCAL_LIBRARY_DIR)/Frameworks",
            "LD_RUNPATH_SEARCH_PATHS": "$(inherited) @executable_path/Frameworks @loader_path/Frameworks",
            "SKIP_INSTALL": "YES",
            "CODE_SIGNING_ALLOWED": "NO",
            "IPHONEOS_DEPLOYMENT_TARGET": deployment_target,
        }
        emit_bc(t_shared, cname, None, {
            **fw_common,
            "APPLICATION_EXTENSION_API_ONLY": "YES",
            "PRODUCT_BUNDLE_IDENTIFIER": "$(APP_BUNDLE_ID).shared",
            "PRODUCT_NAME": "$(TARGET_NAME:c99extidentifier)",
        })
        emit_bc(t_core, cname, None, {
            **fw_common,
            "PRODUCT_BUNDLE_IDENTIFIER": "$(APP_BUNDLE_ID).core",
            "PRODUCT_NAME": "$(TARGET_NAME:c99extidentifier)",
        })
        emit_bc(t_app, cname, None, {
            "PRODUCT_BUNDLE_IDENTIFIER": "$(APP_BUNDLE_ID)",
            "PRODUCT_NAME": "SubsTrackerNative",
            "INFOPLIST_FILE": "Config/App-Info.plist",
            "CODE_SIGN_ENTITLEMENTS": "Config/App.entitlements",
            "GENERATE_INFOPLIST_FILE": "NO",
            "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
            "IPHONEOS_DEPLOYMENT_TARGET": deployment_target,
            "LD_RUNPATH_SEARCH_PATHS": "$(inherited) @executable_path/Frameworks",
            "TARGETED_DEVICE_FAMILY": "1,2",
        })
        emit_bc(t_widget, cname, None, {
            "PRODUCT_BUNDLE_IDENTIFIER": "$(WIDGET_BUNDLE_ID)",
            "PRODUCT_NAME": "SubsTrackerNativeWidget",
            "INFOPLIST_FILE": "Config/Widget-Info.plist",
            "CODE_SIGN_ENTITLEMENTS": "Config/Widget.entitlements",
            "GENERATE_INFOPLIST_FILE": "NO",
            "APPLICATION_EXTENSION_API_ONLY": "YES",
            "IPHONEOS_DEPLOYMENT_TARGET": deployment_target,
            "LD_RUNPATH_SEARCH_PATHS": "$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks",
            "SKIP_INSTALL": "YES",
            "TARGETED_DEVICE_FAMILY": "1,2",
        })
        emit_bc(t_tests, cname, None, {
            "PRODUCT_BUNDLE_IDENTIFIER": "$(APP_BUNDLE_ID).tests",
            "PRODUCT_NAME": "SubsTrackerNativeTests",
            "GENERATE_INFOPLIST_FILE": "YES",
            "BUNDLE_LOADER": "$(TEST_HOST)",
            "TEST_HOST": "$(BUILT_PRODUCTS_DIR)/SubsTrackerNative.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/SubsTrackerNative",
            "IPHONEOS_DEPLOYMENT_TARGET": deployment_target,
            "LD_RUNPATH_SEARCH_PATHS": "$(inherited) @executable_path/Frameworks @loader_path/Frameworks",
        })
        emit_bc(t_uitests, cname, None, {
            "PRODUCT_BUNDLE_IDENTIFIER": "$(APP_BUNDLE_ID).uitests",
            "PRODUCT_NAME": "SubsTrackerNativeUITests",
            "GENERATE_INFOPLIST_FILE": "YES",
            "TEST_TARGET_NAME": "SubsTrackerNative",
            "IPHONEOS_DEPLOYMENT_TARGET": deployment_target,
            "LD_RUNPATH_SEARCH_PATHS": "$(inherited) @executable_path/Frameworks @loader_path/Frameworks",
        })
    lines.append("/* End XCBuildConfiguration section */")
    lines.append("")

    # Build configuration lists
    lines.append("/* Begin XCConfigurationList section */")
    for owner in [proj_uid, t_shared, t_core, t_widget, t_app, t_tests, t_uitests]:
        lines.append(f"\t\t{cfglist_id(owner)} = {{")
        lines.append("\t\t\tisa = XCConfigurationList;")
        lines.append("\t\t\tbuildConfigurations = (")
        for cname, _, _ in configs_spec:
            lines.append(f"\t\t\t\t{cfg_id(owner, cname)} /* {cname} */,")
        lines.append("\t\t\t);")
        lines.append("\t\t\tdefaultConfigurationIsVisible = 0;")
        lines.append("\t\t\tdefaultConfigurationName = Debug;")
        lines.append("\t\t};")
    lines.append("/* End XCConfigurationList section */")
    lines.append("\t};")
    lines.append(f"\trootObject = {proj_uid} /* Project object */;")
    lines.append("}")
    return "\n".join(lines) + "\n"


def build_scheme() -> str:
    t_app = uid("TGT:SubsTrackerNative")
    t_tests = uid("TGT:SubsTrackerNativeTests")
    t_uitests = uid("TGT:SubsTrackerNativeUITests")
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "2600"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{t_app}"
               BuildableName = "SubsTrackerNative.app"
               BlueprintName = "SubsTrackerNative"
               ReferencedContainer = "container:SubsTrackerNative.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference
            skipped = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{t_tests}"
               BuildableName = "SubsTrackerNativeTests.xctest"
               BlueprintName = "SubsTrackerNativeTests"
               ReferencedContainer = "container:SubsTrackerNative.xcodeproj">
            </BuildableReference>
         </TestableReference>
         <TestableReference
            skipped = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{t_uitests}"
               BuildableName = "SubsTrackerNativeUITests.xctest"
               BlueprintName = "SubsTrackerNativeUITests"
               ReferencedContainer = "container:SubsTrackerNative.xcodeproj">
            </BuildableReference>
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{t_app}"
            BuildableName = "SubsTrackerNative.app"
            BlueprintName = "SubsTrackerNative"
            ReferencedContainer = "container:SubsTrackerNative.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{t_app}"
            BuildableName = "SubsTrackerNative.app"
            BlueprintName = "SubsTrackerNative"
            ReferencedContainer = "container:SubsTrackerNative.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
"""


def main() -> None:
    SCHEME_DIR.mkdir(parents=True, exist_ok=True)
    (PROJ_DIR / "project.pbxproj").write_bytes(build_pbxproj().encode("utf-8"))
    (SCHEME_DIR / "SubsTrackerNative.xcscheme").write_bytes(build_scheme().encode("utf-8"))
    print(f"Generated {PROJ_DIR / 'project.pbxproj'}")
    print(f"Generated {SCHEME_DIR / 'SubsTrackerNative.xcscheme'}")


if __name__ == "__main__":
    main()
