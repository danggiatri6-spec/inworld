// ============================================================================
// InRealm All-in-One Skybox Hub (Sensor + Scene Rezzer + Security Orb)
// Single-Prim Unified LSL Script
//
// 1. SENSOR:   Precise 3D AABB Skybox volume check (llGetAgentList + OBJECT_POS)
// 2. REZZER:   Auto-rez on arrival, auto-derez when empty, paginated scene menu,
//              and bidirectional sync with InRealm2 Cloud (/api/v1/sl/rezzer-sync)
// 3. SECURITY: Whitelist enforcement (Owner + RentalBox Tenant/Co-Tenants +
//              Static Whitelist + Temp Guests + optional Group), countdown warning,
//              and auto eject / teleport home for intruders
// ============================================================================

string  CONFIG_NOTECARD = "inrealm_skybox_hub_config";

// --- Sensor Config ---
vector  gBoxHalfSize            = <24.0, 24.0, 15.0>;
vector  gBoxCenterOffset        = <0.0, 0.0, 5.0>;
float   gScanInterval           = 4.0;
float   gDerezDelay             = 30.0;
integer gAutoRezMode            = TRUE;
integer gRezForAuthorizedOnly   = TRUE;

// --- Rezzer & InRealm2 Cloud Config ---
vector  gRezOffset              = <0.0, 0.0, 0.5>;
vector  gRezRotDeg              = <0.0, 0.0, 0.0>;
string  gSelectedScene          = "";
string  gUnitLabel              = "";
string  gInrealmApiBase         = "";
string  gGatewayToken           = "";
integer gBindingId              = 0;
float   gSyncInterval           = 15.0;
integer gAutoToggleBinding      = FALSE;

// --- Security & RentalBox Config ---
integer gSecurityEnabled        = TRUE;
string  gSecurityAction         = "teleport_home"; // teleport_home | eject | warn_only
integer gSecurityWarnSeconds    = 15;
integer gAllowGroup             = FALSE;
list    gStaticWhitelist        = [];
list    gRentalWhitelist        = [];
list    gTempGuests             = [];

string  gRentalApiBase          = "";
string  gRentalUnitCode         = "";
string  gRentalSharedSecret     = "";
string  gCloneTemplateName      = "InRealm_SkyboxHub_Template";
key     gDeployPollReqId        = NULL_KEY;
integer gDeployChannel          = 0;
integer gCloneListenHandle      = 0;
list    gPendingCloneSpecs      = [];
integer gCurrentCloneIdx        = 0;
integer gIsReplicating          = FALSE;

// --- Runtime State ---
integer gDerezChannel           = 0;
key     gRezzedSceneKey         = NULL_KEY;
string  gRezzedSceneName        = "";
integer gIsOccupied             = FALSE;
integer gEmptySince             = 0;

// Intruder warning tracker: strided list [av_key_str, first_warn_unix_time]
list    gWarnedIntruders        = [];

// Timers & HTTP
integer gLastCloudSync          = 0;
integer gLastRentalSync         = 0;
key     gInrealmSyncReqId       = NULL_KEY;
key     gRentalAccessReqId      = NULL_KEY;

// Notecard & Dialog
key     gNotecardQueryId        = NULL_KEY;
integer gNotecardLine           = 0;
integer gDialogChannel          = 0;
integer gListenHandle           = 0;
integer gMenuPage               = 0;
string  gMenuMode               = "main"; // main | scenes | security | rezzer | add_guest | del_guest

// ============================================================================
// Helper Functions
// ============================================================================

list getSceneInventory() {
    list scenes = [];
    integer count = llGetInventoryNumber(INVENTORY_OBJECT);
    integer i;
    for (i = 0; i < count; ++i) {
        string objName = llGetInventoryName(INVENTORY_OBJECT, i);
        if (objName != gCloneTemplateName) {
            scenes += [objName];
        }
    }
    return scenes;
}

integer isAvatarInsideSkybox(vector avPos) {
    vector center = llGetPos() + gBoxCenterOffset;
    vector diff = avPos - center;
    return (
        llFabs(diff.x) <= gBoxHalfSize.x &&
        llFabs(diff.y) <= gBoxHalfSize.y &&
        llFabs(diff.z) <= gBoxHalfSize.z
    );
}

integer isAuthorized(key av) {
    if (av == llGetOwner()) return TRUE;
    string avStr = (string)av;
    if (llListFindList(gStaticWhitelist, [avStr]) != -1) return TRUE;
    if (llListFindList(gRentalWhitelist, [avStr]) != -1) return TRUE;
    if (llListFindList(gTempGuests, [avStr]) != -1) return TRUE;
    if (gAllowGroup && llSameGroup(av)) return TRUE;
    return FALSE;
}

integer isManager(key av) {
    if (av == llGetOwner()) return TRUE;
    // Active tenant / co-tenants from RentalBox can manage scenes & guests
    if (llListFindList(gRentalWhitelist, [(string)av]) != -1) return TRUE;
    return FALSE;
}

integer isSceneAlive() {
    if (gRezzedSceneKey == NULL_KEY) return FALSE;
    return (llGetListLength(llGetObjectDetails(gRezzedSceneKey, [OBJECT_POS])) > 0);
}

updateHoverText() {
    string secTag = "SEC:OFF";
    if (gSecurityEnabled) secTag = "SEC:ON";

    string rezTag = "MANUAL";
    if (gAutoRezMode) rezTag = "AUTO";

    string stateStr = "STANDBY (Derezzed)";
    vector col = <0.65, 0.78, 0.9>;
    if (isSceneAlive()) {
        stateStr = "ACTIVE: " + gRezzedSceneName;
        col = <0.2, 0.92, 0.45>;
    } else if (gIsOccupied) {
        stateStr = "REZZING...";
        col = <1.0, 0.8, 0.2>;
    }

    string sceneLabel = gSelectedScene;
    if (sceneLabel == "") sceneLabel = "(None)";

    llSetText(
        "Rezzer " + gUnitLabel + " [" + rezTag + " | " + secTag + "]\n" +
        "Scene: " + sceneLabel + "\n" +
        stateStr + "\nTouch for Menu",
        col,
        1.0
    );
}

// ============================================================================
// Rezzer Actions
// ============================================================================

derezCurrentScene() {
    if (gRezzedSceneKey != NULL_KEY || gRezzedSceneName != "") {
        llRegionSay(gDerezChannel, "INREALM_DEREZ");
        gRezzedSceneKey = NULL_KEY;
        gRezzedSceneName = "";
    }
    updateHoverText();
}

rezSelectedScene() {
    if (gSelectedScene == "" || llGetInventoryType(gSelectedScene) != INVENTORY_OBJECT) {
        list scenes = getSceneInventory();
        if (llGetListLength(scenes) == 0) {
            llSetText("Skybox Hub Empty: Drop Scene Objects inside", <1.0, 0.3, 0.3>, 1.0);
            return;
        }
        gSelectedScene = llList2String(scenes, 0);
    }

    if (isSceneAlive()) {
        if (gRezzedSceneName == gSelectedScene) {
            updateHoverText();
            return;
        }
        derezCurrentScene();
        llSleep(0.5);
    }

    vector rezPos = llGetPos() + gRezOffset;
    rotation rezRot = llEuler2Rot(gRezRotDeg * DEG_TO_RAD) * llGetRot();
    gRezzedSceneName = gSelectedScene;
    llRezAtRoot(gSelectedScene, rezPos, ZERO_VECTOR, rezRot, gDerezChannel);
    updateHoverText();
}

// ============================================================================
// Security Enforcement
// ============================================================================

enforceSecurityOnIntruder(key av, integer now) {
    string avStr = (string)av;
    integer idx = llListFindList(gWarnedIntruders, [avStr]);
    if (idx == -1) {
        gWarnedIntruders += [avStr, now];
        string actionHint = "teleported home";
        if (gSecurityAction == "eject") actionHint = "ejected from this parcel";
        else if (gSecurityAction == "warn_only") actionHint = "logged as unauthorized";

        llRegionSayTo(
            av,
            0,
            "[InRealm Security] Private Skybox! You have " + (string)gSecurityWarnSeconds
            + " seconds to leave or you will be " + actionHint + "."
        );
        return;
    }

    integer warnedAt = llList2Integer(gWarnedIntruders, idx + 1);
    if ((now - warnedAt) >= gSecurityWarnSeconds) {
        string avName = llKey2Name(av);
        if (gSecurityAction == "teleport_home") {
            llRegionSayTo(av, 0, "[InRealm Security] Returning you home.");
            llTeleportAgentHome(av);
        } else if (gSecurityAction == "eject") {
            llRegionSayTo(av, 0, "[InRealm Security] Ejecting you from parcel.");
            llEjectFromLand(av);
        }
        llOwnerSay("[InRealm Security] Action (" + gSecurityAction + ") executed on " + avName);
        gWarnedIntruders = llDeleteSubList(gWarnedIntruders, idx, idx + 1);
    }
}

pruneWarnedList(list currentIntruderStrings) {
    integer i = llGetListLength(gWarnedIntruders) - 2;
    while (i >= 0) {
        string avStr = llList2String(gWarnedIntruders, i);
        if (llListFindList(currentIntruderStrings, [avStr]) == -1) {
            gWarnedIntruders = llDeleteSubList(gWarnedIntruders, i, i + 1);
        }
        i -= 2;
    }
}

// ============================================================================
// Cloud Sync (InRealm2 Rezzer Sync + RentalBox Access List)
// ============================================================================

syncWithInrealmCloud(string action) {
    if (gInrealmApiBase == "" || gGatewayToken == "") return;
    gLastCloudSync = llGetUnixTime();
    list parcelDet = llGetParcelDetails(llGetPos(), [PARCEL_DETAILS_ID]);
    string parcelUuid = llList2String(parcelDet, 0);

    integer occBool = JSON_FALSE;
    if (gIsOccupied) occBool = JSON_TRUE;
    integer toggleBool = JSON_FALSE;
    if (gAutoToggleBinding) toggleBool = JSON_TRUE;

    string payload = llList2Json(JSON_OBJECT, [
        "binding_id", gBindingId,
        "region_name", llGetRegionName(),
        "parcel_id", parcelUuid,
        "rezzer_scene_name", gSelectedScene,
        "action", action,
        "occupied", occBool,
        "auto_toggle_binding", toggleBool
    ]);

    gInrealmSyncReqId = llHTTPRequest(
        gInrealmApiBase + "/api/v1/sl/rezzer-sync",
        [
            HTTP_METHOD, "POST",
            HTTP_MIMETYPE, "application/json",
            HTTP_CUSTOM_HEADER, "X-InRealm-Gateway", gGatewayToken,
            HTTP_BODY_MAXLENGTH, 4096
        ],
        payload
    );
}


applyDescOverride() {
    string desc = llStringTrim(llGetObjectDesc(), STRING_TRIM);
    if (desc == "" || desc == "(No Description)") return;
    list parts = llParseString2List(desc, [";"], []);
    integer i;
    for (i = 0; i < llGetListLength(parts); ++i) {
        string kv = llStringTrim(llList2String(parts, i), STRING_TRIM);
        if (llSubStringIndex(kv, "UNIT=") == 0) {
            string ov = llStringTrim(llGetSubString(kv, 5, -1), STRING_TRIM);
            if (ov != "") gRentalUnitCode = ov;
        } else if (llSubStringIndex(kv, "BINDING=") == 0) {
            integer bOv = (integer)llStringTrim(llGetSubString(kv, 8, -1), STRING_TRIM);
            if (bOv > 0) gBindingId = bOv;
        } else if (llSubStringIndex(kv, "LABEL=") == 0) {
            string lOv = llStringTrim(llGetSubString(kv, 6, -1), STRING_TRIM);
            if (lOv != "") gUnitLabel = lOv;
        }
    }
}

pollDeployCommands() {
    if (gRentalApiBase == "" || gRentalUnitCode == "" || gRentalSharedSecret == "") return;
    if (llGetInventoryType(gCloneTemplateName) != INVENTORY_OBJECT) return;
    integer ts = llGetUnixTime();
    string sig = llSHA256String(gRentalSharedSecret + ":" + (string)ts + ":" + gRentalUnitCode + ":skybox_hub:deploy");
    string url = gRentalApiBase + "/api/v1/sl/deploy-commands?unit_code=" + llEscapeURL(gRentalUnitCode)
        + "&target_type=skybox_hub&timestamp=" + (string)ts + "&signature=" + sig;
    gDeployPollReqId = llHTTPRequest(url, [HTTP_METHOD, "GET", HTTP_BODY_MAXLENGTH, 8192], "");
}

rezNextClone() {
    if (gCurrentCloneIdx >= llGetListLength(gPendingCloneSpecs)) {
        gPendingCloneSpecs = [];
        gCurrentCloneIdx = 0;
        gIsReplicating = FALSE;
        llOwnerSay("[Skybox Hub] Vertical self-replication completed!");
        return;
    }
    if (llGetInventoryType(gCloneTemplateName) != INVENTORY_OBJECT) {
        gIsReplicating = FALSE;
        gPendingCloneSpecs = [];
        return;
    }
    gIsReplicating = TRUE;
    llRezAtRoot(gCloneTemplateName, llGetPos() + <0.0, 0.0, 1.0>, ZERO_VECTOR, llGetRot(), gDeployChannel);
}

pollRentalAccessList() {
    if (gRentalApiBase == "" || gRentalUnitCode == "" || gRentalSharedSecret == "") return;
    gLastRentalSync = llGetUnixTime();
    integer ts = gLastRentalSync;
    string sig = llSHA256String(gRentalSharedSecret + ":" + (string)ts + ":" + gRentalUnitCode + ":access");
    string url = gRentalApiBase + "/api/v1/sl/access-list?unit_code=" + llEscapeURL(gRentalUnitCode)
        + "&timestamp=" + (string)ts
        + "&signature=" + sig;
    gRentalAccessReqId = llHTTPRequest(url, [HTTP_METHOD, "GET", HTTP_BODY_MAXLENGTH, 4096], "");
}

// ============================================================================
// Unified Dialog Menu
// ============================================================================

openListen(key av) {
    llListenRemove(gListenHandle);
    gListenHandle = llListen(gDialogChannel, "", av, "");
}

showMainMenu(key av) {
    gMenuMode = "main";
    openListen(av);
    string secState = "OFF";
    if (gSecurityEnabled) secState = "ON (" + gSecurityAction + ")";
    string rezState = "MANUAL";
    if (gAutoRezMode) rezState = "AUTO";

    string text = "=== InRealm Skybox Hub ===\n"
        + "Scene: " + gSelectedScene + " | Alive: " + (string)isSceneAlive() + "\n"
        + "Rezzer: " + rezState + " | Security: " + secState + "\n"
        + "Guests: " + (string)llGetListLength(gTempGuests)
        + " | Rental Tenants: " + (string)llGetListLength(gRentalWhitelist);

    list btns = ["Select Scene", "Security Menu", "Rezzer Ctrl", "Sync Cloud", "Status"];
    llDialog(av, text, btns, gDialogChannel);
}

showSceneMenu(key av, integer page) {
    gMenuMode = "scenes";
    openListen(av);
    list scenes = getSceneInventory();
    integer total = llGetListLength(scenes);
    integer perPage = 9;
    integer maxPage = (total - 1) / perPage;
    if (maxPage < 0) maxPage = 0;
    if (page < 0) page = maxPage;
    if (page > maxPage) page = 0;
    gMenuPage = page;

    list btns = ["<< Back", "< Prev", "Next >"];
    integer startIdx = page * perPage;
    integer endIdx = startIdx + perPage - 1;
    if (endIdx >= total) endIdx = total - 1;
    integer i;
    for (i = startIdx; i <= endIdx; ++i) {
        string sName = llList2String(scenes, i);
        if (llStringLength(sName) > 22) sName = llGetSubString(sName, 0, 21);
        btns += [sName];
    }
    llDialog(av, "Select Scene (Page " + (string)(page + 1) + "/" + (string)(maxPage + 1) + ")\nCurrent: " + gSelectedScene, btns, gDialogChannel);
}

showSecurityMenu(key av) {
    gMenuMode = "security";
    openListen(av);
    string secBtn = "Sec: OFF";
    if (gSecurityEnabled) secBtn = "Sec: ON";
    list btns = ["<< Back", secBtn, "Cycle Action", "+ Add Guest", "- Del Guest", "Guest List"];
    llDialog(av, "Security Control\nEnabled: " + (string)gSecurityEnabled + "\nAction: " + gSecurityAction + " (Warn: " + (string)gSecurityWarnSeconds + "s)", btns, gDialogChannel);
}

showRezzerCtrlMenu(key av) {
    gMenuMode = "rezzer";
    openListen(av);
    string autoBtn = "AutoRez: OFF";
    if (gAutoRezMode) autoBtn = "AutoRez: ON";
    list btns = ["<< Back", autoBtn, "Force Rez", "Force Derez"];
    if (av == llGetOwner()) btns += ["Reset Hub"];
    llDialog(av, "Rezzer Control\nAuto Mode: " + (string)gAutoRezMode + "\nDerez Delay: " + (string)((integer)gDerezDelay) + "s", btns, gDialogChannel);
}

// ============================================================================
// Configuration Loader
// ============================================================================

loadConfig() {
    gNotecardLine = 0;
    if (llGetInventoryType(CONFIG_NOTECARD) != INVENTORY_NOTECARD) {
        list scenes = getSceneInventory();
        if (llGetListLength(scenes) > 0 && gSelectedScene == "") gSelectedScene = llList2String(scenes, 0);
        llSetTimerEvent(gScanInterval);
        updateHoverText();
        return;
    }
    llSetText("Loading Skybox Hub config...", <1.0, 0.85, 0.2>, 1.0);
    gNotecardQueryId = llGetNotecardLine(CONFIG_NOTECARD, gNotecardLine);
}

default {
    state_entry() {
        gDerezChannel = -1000000 - (integer)("0x" + llGetSubString((string)llGetKey(), 0, 5));
        gDialogChannel = gDerezChannel - 99;
        gDeployChannel = gDerezChannel - 555;
        loadConfig();
    }

    on_rez(integer start_param) {
        if (start_param < 0) {
            llListenRemove(gCloneListenHandle);
            gCloneListenHandle = llListen(start_param, "", NULL_KEY, "");
            llSetText("Initializing cloned Skybox Hub...", <1.0, 0.85, 0.2>, 1.0);
            return;
        }
        llResetScript();
    }

    changed(integer change) {
        if (change & CHANGED_INVENTORY) loadConfig();
    }

    dataserver(key query_id, string data) {
        if (query_id != gNotecardQueryId) return;
        if (data != EOF) {
            string line = llStringTrim(data, STRING_TRIM);
            if (line != "" && llGetSubString(line, 0, 0) != "#") {
                integer eq = llSubStringIndex(line, "=");
                if (eq > 0) {
                    string k = llStringTrim(llGetSubString(line, 0, eq - 1), STRING_TRIM);
                    string v = llStringTrim(llGetSubString(line, eq + 1, -1), STRING_TRIM);
                    if (k == "BOX_HALF_SIZE") gBoxHalfSize = (vector)v;
                    else if (k == "BOX_CENTER_OFFSET") gBoxCenterOffset = (vector)v;
                    else if (k == "SCAN_INTERVAL") gScanInterval = (float)v;
                    else if (k == "DEREZ_DELAY") gDerezDelay = (float)v;
                    else if (k == "AUTO_REZ_MODE") gAutoRezMode = (integer)v;
                    else if (k == "REZ_FOR_AUTHORIZED_ONLY") gRezForAuthorizedOnly = (integer)v;
                    else if (k == "REZ_OFFSET") gRezOffset = (vector)v;
                    else if (k == "REZ_ROT_DEG") gRezRotDeg = (vector)v;
                    else if (k == "DEFAULT_SCENE" && v != "") gSelectedScene = v;
                    else if (k == "INREALM_API_BASE") gInrealmApiBase = v;
                    else if (k == "INREALM_GATEWAY_TOKEN") gGatewayToken = v;
                    else if (k == "INREALM_BINDING_ID") gBindingId = (integer)v;
                    else if (k == "SYNC_INTERVAL") gSyncInterval = (float)v;
                    else if (k == "AUTO_TOGGLE_BINDING") gAutoToggleBinding = (integer)v;
                    else if (k == "SECURITY_ENABLED") gSecurityEnabled = (integer)v;
                    else if (k == "SECURITY_ACTION" && v != "") gSecurityAction = llToLower(v);
                    else if (k == "SECURITY_WARN_SECONDS") gSecurityWarnSeconds = (integer)v;
                    else if (k == "ALLOW_GROUP") gAllowGroup = (integer)v;
                    else if (k == "STATIC_WHITELIST" && v != "") gStaticWhitelist = llCSV2List(v);
                    else if (k == "RENTAL_API_BASE") gRentalApiBase = v;
                    else if (k == "RENTAL_UNIT_CODE") gRentalUnitCode = v;
                    else if (k == "RENTAL_SHARED_SECRET") gRentalSharedSecret = v;
                    else if (k == "CLONE_TEMPLATE_NAME" && v != "") gCloneTemplateName = v;
                }
            }
            gNotecardLine++;
            gNotecardQueryId = llGetNotecardLine(CONFIG_NOTECARD, gNotecardLine);
        } else {
            if (gScanInterval < 2.0) gScanInterval = 4.0;
            if (gSyncInterval < 5.0) gSyncInterval = 15.0;
            list scenes = getSceneInventory();
            applyDescOverride();
            if (gSelectedScene == "" && llGetListLength(scenes) > 0) gSelectedScene = llList2String(scenes, 0);
            llSetTimerEvent(gScanInterval);
            updateHoverText();
            pollRentalAccessList();
            pollDeployCommands();
            syncWithInrealmCloud("poll");
        }
    }

    object_rez(key id) {
        if (gIsReplicating && gCurrentCloneIdx < llGetListLength(gPendingCloneSpecs)) {
            string cObj = llList2String(gPendingCloneSpecs, gCurrentCloneIdx);
            string newCode = llJsonGetValue(cObj, ["unit_code"]);
            string newLabel = llJsonGetValue(cObj, ["name"]);
            if (newLabel == JSON_INVALID || newLabel == "") newLabel = newCode;
            float zOff = (float)llJsonGetValue(cObj, ["z_offset"]);
            integer newBindingId = (integer)llJsonGetValue(cObj, ["binding_id"]);
            vector targetPos = llGetPos() + <0.0, 0.0, zOff>;
            if (targetPos.z > 4090.0) targetPos.z = 4090.0;
            if (targetPos.z < 1.0) targetPos.z = 1.0;

            string initMsg = llList2Json(JSON_OBJECT, [
                "cmd", "INIT_CLONE",
                "unit_code", newCode,
                "unit_label", newLabel,
                "binding_id", newBindingId,
                "target_pos", (string)targetPos
            ]);
            llSleep(0.6);
            llRegionSayTo(id, gDeployChannel, initMsg);
            llOwnerSay("[Skybox Hub] Deployed " + newCode + " (Binding=" + (string)newBindingId + ") -> " + (string)targetPos);
            gCurrentCloneIdx++;
            rezNextClone();
            return;
        }
        gRezzedSceneKey = id;
        updateHoverText();
    }

    timer() {
        integer now = llGetUnixTime();
        integer prevOccupied = gIsOccupied;

        // 1. Unified 3D AABB Sensor Scan for both Security & Rezzer
        list agents = llGetAgentList(AGENT_LIST_PARCEL, []);
        integer total = llGetListLength(agents);
        integer validCount = 0;
        list activeIntruders = [];

        integer i;
        for (i = 0; i < total; ++i) {
            key av = llList2Key(agents, i);
            list det = llGetObjectDetails(av, [OBJECT_POS]);
            if (llGetListLength(det) > 0 && isAvatarInsideSkybox(llList2Vector(det, 0))) {
                integer auth = isAuthorized(av);
                if (gSecurityEnabled && !auth) {
                    activeIntruders += [(string)av];
                    enforceSecurityOnIntruder(av, now);
                }
                if (auth || !gRezForAuthorizedOnly) {
                    validCount++;
                }
            }
        }
        pruneWarnedList(activeIntruders);

        // 2. Auto Rez / Auto Derez State Machine
        if (gAutoRezMode) {
            if (validCount > 0) {
                gIsOccupied = TRUE;
                gEmptySince = 0;
                if (!isSceneAlive()) {
                    rezSelectedScene();
                }
            } else {
                gIsOccupied = FALSE;
                if (isSceneAlive()) {
                    if (gEmptySince == 0) {
                        gEmptySince = now;
                    } else if ((now - gEmptySince) >= (integer)gDerezDelay) {
                        derezCurrentScene();
                        gEmptySince = 0;
                    }
                }
            }
            updateHoverText();
        }

        // 3. Periodic Cloud Syncs (InRealm2 + RentalBox)
        if (gInrealmApiBase != "" && gGatewayToken != "") {
            if ((prevOccupied != gIsOccupied) || ((now - gLastCloudSync) >= (integer)gSyncInterval)) {
                syncWithInrealmCloud("poll");
            }
        }
        if (gRentalApiBase != "" && gRentalUnitCode != "" && gRentalSharedSecret != "") {
            if ((now - gLastRentalSync) >= 30) {
                pollRentalAccessList();
                pollDeployCommands();
            }
        }
    }

    http_response(key request_id, integer status, list metadata, string body) {
        if (status != 200) return;

        if (request_id == gInrealmSyncReqId) {
            string cloudScene = llJsonGetValue(body, ["active_rezzer_scene"]);
            if (cloudScene != JSON_INVALID && cloudScene != JSON_NULL && cloudScene != "") {
                if (cloudScene != gSelectedScene && llGetInventoryType(cloudScene) == INVENTORY_OBJECT) {
                    gSelectedScene = cloudScene;
                    llOwnerSay("[Skybox Hub] Cloud switched paired scene -> " + gSelectedScene);
                    if (gIsOccupied || !gAutoRezMode || isSceneAlive()) {
                        rezSelectedScene();
                    } else {
                        updateHoverText();
                    }
                }
            }
        } else if (request_id == gDeployPollReqId) {
            if (llJsonGetValue(body, ["has_job"]) == JSON_TRUE) {
                string mName = llJsonGetValue(body, ["master_name"]);
                if (mName != JSON_INVALID && mName != "") {
                    gUnitLabel = mName;
                    llSetObjectName("Rezzer " + mName);
                    updateHoverText();
                }
                string clonesJson = llJsonGetValue(body, ["clones"]);
                if (clonesJson != JSON_INVALID && clonesJson != JSON_NULL) {
                    gPendingCloneSpecs = llJson2List(clonesJson);
                    gCurrentCloneIdx = 0;
                    llOwnerSay("[Skybox Hub] Received vertical replication job (" + (string)llGetListLength(gPendingCloneSpecs) + " clones). Starting...");
                    rezNextClone();
                }
            }
        } else if (request_id == gRentalAccessReqId) {
            string arrJson = llJsonGetValue(body, ["allowed_uuids"]);
            if (arrJson != JSON_INVALID && arrJson != JSON_NULL) {
                gRentalWhitelist = llJson2List(arrJson);
            }
        }
    }

    touch_start(integer total_number) {
        key av = llDetectedKey(0);
        if (!isManager(av)) {
            llRegionSayTo(av, 0, "[InRealm Skybox Hub] Only the owner or active tenant can access controls.");
            return;
        }
        showMainMenu(av);
    }

    listen(integer channel, string name, key id, string msg) {
        if (channel != gDialogChannel) {
            if (llGetOwnerKey(id) != llGetOwner()) return;
            if (llJsonGetValue(msg, ["cmd"]) == "INIT_CLONE") {
                llListenRemove(gCloneListenHandle);
                string newCode = llJsonGetValue(msg, ["unit_code"]);
                string newLabel = llJsonGetValue(msg, ["unit_label"]);
                if (newLabel == JSON_INVALID || newLabel == "") newLabel = newCode;
                integer newBinding = (integer)llJsonGetValue(msg, ["binding_id"]);
                vector targetPos = (vector)llJsonGetValue(msg, ["target_pos"]);
                string newDesc = "UNIT=" + newCode + ";LABEL=" + newLabel;
                if (newBinding > 0) newDesc += ";BINDING=" + (string)newBinding;
                llSetObjectDesc(newDesc);
                llSetObjectName("Rezzer " + newLabel);
                gUnitLabel = newLabel;
                llSetRegionPos(targetPos);
                gRentalUnitCode = newCode;
                if (newBinding > 0) gBindingId = newBinding;
                loadConfig();
            }
            return;
        }
        llListenRemove(gListenHandle);

        if (msg == "<< Back") { showMainMenu(id); return; }

        if (gMenuMode == "main") {
            if (msg == "Select Scene") showSceneMenu(id, 0);
            else if (msg == "Security Menu") showSecurityMenu(id);
            else if (msg == "Rezzer Ctrl") showRezzerCtrlMenu(id);
            else if (msg == "Sync Cloud") {
                pollRentalAccessList();
                syncWithInrealmCloud("poll");
                llRegionSayTo(id, 0, "[Skybox Hub] Cloud sync triggered.");
            } else if (msg == "Status") {
                llRegionSayTo(id, 0, "Scene: " + gSelectedScene + " | Alive: " + (string)isSceneAlive()
                    + " | Security: " + (string)gSecurityEnabled + " (" + gSecurityAction + ")");
            }
            return;
        }

        if (gMenuMode == "scenes") {
            if (msg == "< Prev") { showSceneMenu(id, gMenuPage - 1); return; }
            if (msg == "Next >") { showSceneMenu(id, gMenuPage + 1); return; }
            list scenes = getSceneInventory();
            integer i;
            for (i = 0; i < llGetListLength(scenes); ++i) {
                string sName = llList2String(scenes, i);
                if (sName == msg || llGetSubString(sName, 0, 21) == msg) {
                    gSelectedScene = sName;
                    llRegionSayTo(id, 0, "[Skybox Hub] Switching paired scene -> " + gSelectedScene);
                    if (gIsOccupied || !gAutoRezMode || isSceneAlive()) rezSelectedScene();
                    else updateHoverText();
                    syncWithInrealmCloud("select");
                    return;
                }
            }
            return;
        }

        if (gMenuMode == "security") {
            if (msg == "Sec: ON" || msg == "Sec: OFF") {
                gSecurityEnabled = !gSecurityEnabled;
                if (!gSecurityEnabled) gWarnedIntruders = [];
                updateHoverText();
                showSecurityMenu(id);
            } else if (msg == "Cycle Action") {
                if (gSecurityAction == "teleport_home") gSecurityAction = "eject";
                else if (gSecurityAction == "eject") gSecurityAction = "warn_only";
                else gSecurityAction = "teleport_home";
                showSecurityMenu(id);
            } else if (msg == "+ Add Guest") {
                gMenuMode = "add_guest";
                openListen(id);
                llTextBox(id, "Enter Avatar UUID to ADD to Skybox Guest Whitelist:", gDialogChannel);
            } else if (msg == "- Del Guest") {
                gMenuMode = "del_guest";
                openListen(id);
                llTextBox(id, "Enter Avatar UUID to REMOVE from Skybox Guest Whitelist:", gDialogChannel);
            } else if (msg == "Guest List") {
                llRegionSayTo(id, 0, "Temp Guests: " + llList2CSV(gTempGuests));
                llRegionSayTo(id, 0, "Rental Tenants: " + llList2CSV(gRentalWhitelist));
            }
            return;
        }

        if (gMenuMode == "add_guest") {
            string u = llStringTrim(msg, STRING_TRIM);
            if (u != "" && llListFindList(gTempGuests, [u]) == -1) gTempGuests += [u];
            llRegionSayTo(id, 0, "[Security] Added guest: " + u);
            showSecurityMenu(id);
            return;
        }

        if (gMenuMode == "del_guest") {
            string u = llStringTrim(msg, STRING_TRIM);
            integer idx = llListFindList(gTempGuests, [u]);
            if (idx != -1) gTempGuests = llDeleteSubList(gTempGuests, idx, idx);
            llRegionSayTo(id, 0, "[Security] Removed guest: " + u);
            showSecurityMenu(id);
            return;
        }

        if (gMenuMode == "rezzer") {
            if (msg == "AutoRez: ON" || msg == "AutoRez: OFF") {
                gAutoRezMode = !gAutoRezMode;
                updateHoverText();
                showRezzerCtrlMenu(id);
            } else if (msg == "Force Rez") {
                rezSelectedScene();
                syncWithInrealmCloud("select");
            } else if (msg == "Force Derez") {
                derezCurrentScene();
            } else if (msg == "Reset Hub" && id == llGetOwner()) {
                llResetScript();
            }
        }
    }
}
