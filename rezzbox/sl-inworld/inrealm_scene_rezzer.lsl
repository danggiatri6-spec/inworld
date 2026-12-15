// ============================================================================
// InRealm Skybox Scene Rezzer Box (LSL) - Bidirectional InRealm2 Cloud Sync
// Features:
//  - Auto-discovers all Scene Objects inside inventory (paginated menu)
//  - Precise 3D AABB Skybox Occupancy Sensor (only rez when Avatar is inside,
//    auto-derez after DEREZ_DELAY seconds when empty)
//  - Bidirectional sync with InRealm2 Cloud (/api/v1/sl/rezzer-sync):
//    * Selecting a scene in SL automatically switches the paired InRealm2 cloud scene
//    * Activating a preset in Owner Web Console automatically switches the SL Rezz Box
// ============================================================================

string  CONFIG_NOTECARD = "inrealm_rezzer_config";

vector  gBoxHalfSize       = <24.0, 24.0, 15.0>;
vector  gBoxCenterOffset   = <0.0, 0.0, 5.0>;
vector  gRezOffset         = <0.0, 0.0, 0.5>;
vector  gRezRotDeg         = <0.0, 0.0, 0.0>;
string  gSelectedScene     = "";
float   gScanInterval      = 5.0;
float   gDerezDelay        = 30.0;
integer gAutoMode          = TRUE;
string  gAccessMode        = "all";

// InRealm2 Cloud Sync Config
string  gInrealmApiBase    = "";
string  gGatewayToken      = "";
integer gBindingId         = 0;
float   gSyncInterval      = 15.0;
integer gAutoToggleBinding = FALSE;
integer gLastSyncTime      = 0;
key     gSyncReqId         = NULL_KEY;

// Runtime state
integer gDerezChannel      = 0;
key     gRezzedSceneKey    = NULL_KEY;
string  gRezzedSceneName   = "";
integer gIsOccupied        = FALSE;
integer gEmptySince        = 0;

// Notecard & Dialog
key     gNotecardQueryId   = NULL_KEY;
integer gNotecardLine      = 0;
integer gDialogChannel     = 0;
integer gListenHandle      = 0;
integer gMenuPage          = 0;
list    gAllowedTenants    = [];

list getSceneInventory() {
    list scenes = [];
    integer count = llGetInventoryNumber(INVENTORY_OBJECT);
    integer i;
    for (i = 0; i < count; ++i) {
        scenes += [llGetInventoryName(INVENTORY_OBJECT, i)];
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

integer countAvatarsInSkybox() {
    list agents = llGetAgentList(AGENT_LIST_PARCEL, []);
    integer total = llGetListLength(agents);
    integer inside = 0;
    integer i;
    for (i = 0; i < total; ++i) {
        key av = llList2Key(agents, i);
        list details = llGetObjectDetails(av, [OBJECT_POS]);
        if (llGetListLength(details) > 0 && isAvatarInsideSkybox(llList2Vector(details, 0))) {
            inside++;
        }
    }
    return inside;
}

integer isSceneAlive() {
    if (gRezzedSceneKey == NULL_KEY) return FALSE;
    return (llGetListLength(llGetObjectDetails(gRezzedSceneKey, [OBJECT_POS])) > 0);
}

updateHoverText() {
    string modeStr = "AUTO";
    if (!gAutoMode) modeStr = "MANUAL";
    string cloudTag = "";
    if (gInrealmApiBase != "" && gGatewayToken != "") cloudTag = " + CLOUD";

    string stateStr = "STANDBY (Derezzed)";
    vector col = <0.65, 0.75, 0.85>;
    if (isSceneAlive()) {
        stateStr = "ACTIVE: " + gRezzedSceneName;
        col = <0.2, 0.9, 0.45>;
    } else if (gIsOccupied) {
        stateStr = "REZZING...";
        col = <1.0, 0.8, 0.2>;
    }

    string sceneLabel = gSelectedScene;
    if (sceneLabel == "") sceneLabel = "(None)";
    llSetText(
        "InRealm Scene Rezzer [" + modeStr + cloudTag + "]\n" +
        "Scene: " + sceneLabel + "\n" +
        stateStr + "\nTouch to Select Scene",
        col,
        1.0
    );
}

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
            llSetText("Rezzer Empty: Drop Scene Objects inside", <1.0, 0.3, 0.3>, 1.0);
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

syncWithInrealmCloud(string action) {
    if (gInrealmApiBase == "" || gGatewayToken == "") return;
    gLastSyncTime = llGetUnixTime();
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

    gSyncReqId = llHTTPRequest(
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

integer canUseMenu(key av) {
    if (av == llGetOwner()) return TRUE;
    if (gAccessMode == "all") return TRUE;
    if (gAccessMode == "tenant") return (llListFindList(gAllowedTenants, [(string)av]) != -1);
    return FALSE;
}

showSceneMenu(key av, integer page) {
    list scenes = getSceneInventory();
    integer total = llGetListLength(scenes);
    integer perPage = 9;
    integer maxPage = (total - 1) / perPage;
    if (maxPage < 0) maxPage = 0;
    if (page < 0) page = maxPage;
    if (page > maxPage) page = 0;
    gMenuPage = page;

    list buttons = [];
    if (av == llGetOwner()) {
        if (gAutoMode) buttons += ["Auto: ON"];
        else buttons += ["Auto: OFF"];
        buttons += ["Force Rez", "Force Derez"];
    } else {
        buttons += ["Status", "<< Prev", "Next >>"];
    }

    integer startIdx = page * perPage;
    integer endIdx = startIdx + perPage - 1;
    if (endIdx >= total) endIdx = total - 1;
    integer i;
    for (i = startIdx; i <= endIdx; ++i) {
        string sName = llList2String(scenes, i);
        if (llStringLength(sName) > 22) sName = llGetSubString(sName, 0, 21);
        buttons += [sName];
    }

    string info = "InRealm Scene Rezzer (Page " + (string)(page + 1) + "/" + (string)(maxPage + 1) + ")\n"
        + "Selected: " + gSelectedScene + "\n"
        + "Occupied: " + (string)gIsOccupied + " | Auto Derez: " + (string)((integer)gDerezDelay) + "s";

    llListenRemove(gListenHandle);
    gListenHandle = llListen(gDialogChannel, "", av, "");
    llDialog(av, info, buttons, gDialogChannel);
}

loadConfig() {
    gNotecardLine = 0;
    if (llGetInventoryType(CONFIG_NOTECARD) != INVENTORY_NOTECARD) {
        list scenes = getSceneInventory();
        if (llGetListLength(scenes) > 0 && gSelectedScene == "") gSelectedScene = llList2String(scenes, 0);
        llSetTimerEvent(gScanInterval);
        updateHoverText();
        return;
    }
    gNotecardQueryId = llGetNotecardLine(CONFIG_NOTECARD, gNotecardLine);
}

default {
    state_entry() {
        gDerezChannel = -1000000 - (integer)("0x" + llGetSubString((string)llGetKey(), 0, 5));
        gDialogChannel = gDerezChannel - 77;
        loadConfig();
    }

    on_rez(integer start_param) { llResetScript(); }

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
                    else if (k == "REZ_OFFSET") gRezOffset = (vector)v;
                    else if (k == "REZ_ROT_DEG") gRezRotDeg = (vector)v;
                    else if (k == "DEFAULT_SCENE" && v != "") gSelectedScene = v;
                    else if (k == "SCAN_INTERVAL") gScanInterval = (float)v;
                    else if (k == "DEREZ_DELAY") gDerezDelay = (float)v;
                    else if (k == "AUTO_MODE") gAutoMode = (integer)v;
                    else if (k == "ACCESS_MODE") gAccessMode = llToLower(v);
                    else if (k == "INREALM_API_BASE") gInrealmApiBase = v;
                    else if (k == "INREALM_GATEWAY_TOKEN") gGatewayToken = v;
                    else if (k == "INREALM_BINDING_ID") gBindingId = (integer)v;
                    else if (k == "SYNC_INTERVAL") gSyncInterval = (float)v;
                    else if (k == "AUTO_TOGGLE_BINDING") gAutoToggleBinding = (integer)v;
                }
            }
            gNotecardLine++;
            gNotecardQueryId = llGetNotecardLine(CONFIG_NOTECARD, gNotecardLine);
        } else {
            if (gScanInterval < 2.0) gScanInterval = 5.0;
            if (gSyncInterval < 5.0) gSyncInterval = 15.0;
            list scenes = getSceneInventory();
            if (gSelectedScene == "" && llGetListLength(scenes) > 0) gSelectedScene = llList2String(scenes, 0);
            llSetTimerEvent(gScanInterval);
            updateHoverText();
            syncWithInrealmCloud("poll");
        }
    }

    object_rez(key id) {
        gRezzedSceneKey = id;
        updateHoverText();
    }

    timer() {
        integer now = llGetUnixTime();
        integer prevOccupied = gIsOccupied;

        if (gAutoMode) {
            integer count = countAvatarsInSkybox();
            if (count > 0) {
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

        // Periodic poll to pick up scene switches triggered from Owner Web Console
        if (gInrealmApiBase != "" && gGatewayToken != "") {
            if ((prevOccupied != gIsOccupied) || ((now - gLastSyncTime) >= (integer)gSyncInterval)) {
                syncWithInrealmCloud("poll");
            }
        }
    }

    http_response(key request_id, integer status, list metadata, string body) {
        if (request_id != gSyncReqId || status != 200) return;
        string cloudScene = llJsonGetValue(body, ["active_rezzer_scene"]);
        if (cloudScene != JSON_INVALID && cloudScene != JSON_NULL && cloudScene != "") {
            if (cloudScene != gSelectedScene && llGetInventoryType(cloudScene) == INVENTORY_OBJECT) {
                gSelectedScene = cloudScene;
                llOwnerSay("[InRealm Rezzer] Cloud switched paired scene -> " + gSelectedScene);
                if (gIsOccupied || !gAutoMode || isSceneAlive()) {
                    rezSelectedScene();
                } else {
                    updateHoverText();
                }
            }
        }
    }

    link_message(integer sender_num, integer num, string str, key id) {
        if (num == 301) {
            gAllowedTenants = llCSV2List(str);
        } else if (num == 302 && gAutoMode) {
            if (str == "SENSOR_OCCUPIED") {
                gIsOccupied = TRUE;
                gEmptySince = 0;
                if (!isSceneAlive()) rezSelectedScene();
                syncWithInrealmCloud("poll");
            } else if (str == "SENSOR_EMPTY") {
                gIsOccupied = FALSE;
                if (isSceneAlive()) derezCurrentScene();
                syncWithInrealmCloud("poll");
            }
        }
    }

    touch_start(integer total_number) {
        key av = llDetectedKey(0);
        if (!canUseMenu(av)) {
            llRegionSayTo(av, 0, "[InRealm Rezzer] You do not have permission to switch scenes here.");
            return;
        }
        showSceneMenu(av, 0);
    }

    listen(integer channel, string name, key id, string msg) {
        if (channel != gDialogChannel) return;
        llListenRemove(gListenHandle);

        if (msg == "<< Prev") { showSceneMenu(id, gMenuPage - 1); return; }
        if (msg == "Next >>") { showSceneMenu(id, gMenuPage + 1); return; }
        if (msg == "Auto: ON" && id == llGetOwner()) { gAutoMode = FALSE; updateHoverText(); return; }
        if (msg == "Auto: OFF" && id == llGetOwner()) { gAutoMode = TRUE; updateHoverText(); return; }
        if (msg == "Force Rez" && id == llGetOwner()) { rezSelectedScene(); syncWithInrealmCloud("select"); return; }
        if (msg == "Force Derez" && id == llGetOwner()) { derezCurrentScene(); return; }
        if (msg == "Status") {
            llRegionSayTo(id, 0, "Scene: " + gSelectedScene + " | Alive: " + (string)isSceneAlive());
            return;
        }

        list scenes = getSceneInventory();
        integer i;
        for (i = 0; i < llGetListLength(scenes); ++i) {
            string sName = llList2String(scenes, i);
            if (sName == msg || llGetSubString(sName, 0, 21) == msg) {
                gSelectedScene = sName;
                llRegionSayTo(id, 0, "[InRealm Rezzer] Switching paired scene to: " + gSelectedScene);
                if (gIsOccupied || !gAutoMode || isSceneAlive()) {
                    rezSelectedScene();
                } else {
                    updateHoverText();
                }
                // Notify InRealm2 Cloud to switch paired RegionBinding scene
                syncWithInrealmCloud("select");
                return;
            }
        }
    }
}
