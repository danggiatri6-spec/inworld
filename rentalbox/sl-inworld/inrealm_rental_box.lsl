// ============================================================================
// InRealm SL Rental Box Main Script (LSL)
// Features:
//  - Notecard-driven configuration (inrealm_rental_config)
//  - Native llSHA256String anti-replay signature
//  - Automatic L$ payment processing + quick-pay buttons synced from cloud
//  - Floating hover text with color states (Vacant=Green, Occupied=Blue, Grace=Orange)
//  - Tenant & Owner dialog menus (Sync, Expiry Info, Add/Remove Co-Tenant)
// ============================================================================

string CONFIG_NOTECARD = "inrealm_rental_config";
string gApiBase = "";
string gUnitCode = "";
string gSharedSecret = "";
float  gHeartbeatInterval = 60.0;

key    gNotecardQueryId = NULL_KEY;
integer gNotecardLine = 0;

key    gHeartbeatReqId = NULL_KEY;
key    gPaymentReqId = NULL_KEY;
key    gCoTenantReqId = NULL_KEY;
key    gReinviteReqId = NULL_KEY;
key    gExtraPrimReqId = NULL_KEY;
key    gExtraPrimActor = NULL_KEY;
list   gCoTenantUuids = [];
// Vertical Self-Replication state
string CLONE_TEMPLATE_NAME = "InRealm_RentalBox_Template";
key    gDeployPollReqId = NULL_KEY;
integer gDeployChannel = 0;
integer gCloneListenHandle = 0;
list   gPendingCloneSpecs = []; // JSON strings of pending clones
integer gCurrentCloneIdx = 0;

string gCurrentStatus = "vacant";
string gCurrentTenantUuid = "";
string gCurrentTenantName = "";
string gUnitSlurl = "";
integer gPricePerWeek = 250;
integer gDialogChannel = -884210;
integer gListenHandle = 0;
string gPendingAction = "";

// Last payer info for potential error notification / refund
key    gLastPayerId = NULL_KEY;
integer gLastPaidAmount = 0;

string makeSignature(list parts) {
    string raw = gSharedSecret + ":" + llDumpList2String(parts, ":");
    return llSHA256String(raw);
}

vector parseHoverColor(string jsonBody) {
    string rStr = llJsonGetValue(jsonBody, ["hover_color", 0]);
    string gStr = llJsonGetValue(jsonBody, ["hover_color", 1]);
    string bStr = llJsonGetValue(jsonBody, ["hover_color", 2]);
    if (rStr == JSON_INVALID || gStr == JSON_INVALID || bStr == JSON_INVALID) {
        return <0.2, 0.9, 0.4>;
    }
    return <(float)rStr, (float)gStr, (float)bStr>;
}

applyCloudState(string jsonBody) {
    string status = llJsonGetValue(jsonBody, ["status"]);
    string hoverText = llJsonGetValue(jsonBody, ["hover_text"]);
    string priceStr = llJsonGetValue(jsonBody, ["price_per_week"]);
    string tenantUuid = llJsonGetValue(jsonBody, ["tenant_uuid"]);
    string tenantName = llJsonGetValue(jsonBody, ["tenant_name"]);

    if (status != JSON_INVALID) gCurrentStatus = status;
    if (priceStr != JSON_INVALID) gPricePerWeek = (integer)priceStr;
    if (tenantUuid != JSON_INVALID && tenantUuid != JSON_NULL) gCurrentTenantUuid = tenantUuid;
    else gCurrentTenantUuid = "";
    if (tenantName != JSON_INVALID && tenantName != JSON_NULL) gCurrentTenantName = tenantName;
    else gCurrentTenantName = "";
    string slurlVal = llJsonGetValue(jsonBody, ["slurl"]);
    if (slurlVal != JSON_INVALID && slurlVal != JSON_NULL) gUnitSlurl = slurlVal;
    gCoTenantUuids = [];
    string coJson = llJsonGetValue(jsonBody, ["co_tenants"]);
    if (coJson != JSON_INVALID && coJson != JSON_NULL) {
        list coObjs = llJson2List(coJson);
        integer ci;
        for (ci = 0; ci < llGetListLength(coObjs); ++ci) {
            string cu = llJsonGetValue(llList2String(coObjs, ci), ["uuid"]);
            if (cu != JSON_INVALID) gCoTenantUuids += [cu];
        }
    }

    vector color = parseHoverColor(jsonBody);
    if (hoverText != JSON_INVALID) {
        llSetText(hoverText, color, 1.0);
    }

    // Update quick-pay buttons dynamically (1w, 2w, 4w)
    if (gCurrentStatus == "maintenance") {
        llSetPayPrice(PAY_HIDE, [PAY_HIDE, PAY_HIDE, PAY_HIDE, PAY_HIDE]);
    } else {
        integer b1 = (integer)llJsonGetValue(jsonBody, ["quick_pay_buttons", 0]);
        integer b2 = (integer)llJsonGetValue(jsonBody, ["quick_pay_buttons", 1]);
        integer b3 = (integer)llJsonGetValue(jsonBody, ["quick_pay_buttons", 2]);
        if (b1 <= 0) b1 = gPricePerWeek;
        if (b2 <= 0) b2 = gPricePerWeek * 2;
        if (b3 <= 0) b3 = gPricePerWeek * 4;
        llSetPayPrice(b1, [b1, b2, b3, PAY_HIDE]);
    }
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
            if (ov != "") gUnitCode = ov;
        }
    }
}

string findCloneTemplate() {
    if (llGetInventoryType(CLONE_TEMPLATE_NAME) == INVENTORY_OBJECT) return CLONE_TEMPLATE_NAME;
    if (llGetInventoryNumber(INVENTORY_OBJECT) > 0) return llGetInventoryName(INVENTORY_OBJECT, 0);
    return "";
}

pollDeployCommands() {
    if (gApiBase == "" || gUnitCode == "" || gSharedSecret == "") return;
    if (findCloneTemplate() == "") return; // Only Master boxes carrying a template poll for replication jobs
    integer ts = llGetUnixTime();
    string sig = makeSignature([(string)ts, gUnitCode, "rental_box", "deploy"]);
    string url = gApiBase + "/api/v1/sl/deploy-commands?unit_code=" + llEscapeURL(gUnitCode)
        + "&target_type=rental_box&timestamp=" + (string)ts + "&signature=" + sig;
    gDeployPollReqId = llHTTPRequest(url, [HTTP_METHOD, "GET", HTTP_BODY_MAXLENGTH, 8192], "");
}

rezNextClone() {
    if (gCurrentCloneIdx >= llGetListLength(gPendingCloneSpecs)) {
        gPendingCloneSpecs = [];
        gCurrentCloneIdx = 0;
        llOwnerSay("[RentalBox] Vertical self-replication completed!");
        return;
    }
    string tpl = findCloneTemplate();
    if (tpl == "") {
        llOwnerSay("[RentalBox] Missing template object '" + CLONE_TEMPLATE_NAME + "' inside inventory!");
        gPendingCloneSpecs = [];
        return;
    }
    llRezAtRoot(tpl, llGetPos() + <0.0, 0.0, 1.0>, ZERO_VECTOR, llGetRot(), gDeployChannel);
}

sendHeartbeat() {
    if (gApiBase == "" || gUnitCode == "" || gSharedSecret == "") return;
    integer ts = llGetUnixTime();
    string objKey = (string)llGetKey();
    string sig = makeSignature([(string)ts, gUnitCode, objKey]);
    list parcelDetails = llGetParcelDetails(llGetPos(), [PARCEL_DETAILS_ID]);
    string parcelUuid = llList2String(parcelDetails, 0);

    string payload = llList2Json(JSON_OBJECT, [
        "unit_code", gUnitCode,
        "object_key", objKey,
        "region_name", llGetRegionName(),
        "parcel_uuid", parcelUuid,
        "position", (string)llGetPos(),
        "timestamp", ts,
        "signature", sig
    ]);

    gHeartbeatReqId = llHTTPRequest(
        gApiBase + "/api/v1/sl/heartbeat",
        [HTTP_METHOD, "POST", HTTP_MIMETYPE, "application/json", HTTP_BODY_MAXLENGTH, 8192],
        payload
    );
}

loadConfig() {
    gApiBase = "";
    gUnitCode = "";
    gSharedSecret = "";
    gNotecardLine = 0;
    if (llGetInventoryType(CONFIG_NOTECARD) != INVENTORY_NOTECARD) {
        llSetText("MISSING NOTECARD: " + CONFIG_NOTECARD, <1.0, 0.2, 0.2>, 1.0);
        return;
    }
    llSetText("Loading RentalBox config...", <1.0, 0.9, 0.2>, 1.0);
    gNotecardQueryId = llGetNotecardLine(CONFIG_NOTECARD, gNotecardLine);
}

default {
    state_entry() {
        gDialogChannel = -100000 - (integer)llFrand(900000.0);
        gDeployChannel = -2100000 - (integer)("0x" + llGetSubString((string)llGetKey(), 0, 5));
        loadConfig();
    }

    on_rez(integer start_param) {
        if (start_param < 0) {
            // Rezzed as an auto-replicated clone: wait for Master's INIT_CLONE packet
            llListenRemove(gCloneListenHandle);
            gCloneListenHandle = llListen(start_param, "", NULL_KEY, "");
            llSetText("Initializing cloned RentalBox...", <1.0, 0.85, 0.2>, 1.0);
            return;
        }
        llResetScript();
    }

    object_rez(key childId) {
        if (gCurrentCloneIdx < llGetListLength(gPendingCloneSpecs)) {
            string cObj = llList2String(gPendingCloneSpecs, gCurrentCloneIdx);
            string newCode = llJsonGetValue(cObj, ["unit_code"]);
            string newLabel = llJsonGetValue(cObj, ["name"]);
            if (newLabel == JSON_INVALID || newLabel == "") newLabel = newCode;
            float zOff = (float)llJsonGetValue(cObj, ["z_offset"]);
            vector targetPos = llGetPos() + <0.0, 0.0, zOff>;
            if (targetPos.z > 4090.0) targetPos.z = 4090.0;
            if (targetPos.z < 1.0) targetPos.z = 1.0;

            string initMsg = llList2Json(JSON_OBJECT, [
                "cmd", "INIT_CLONE",
                "unit_code", newCode,
                "unit_label", newLabel,
                "target_pos", (string)targetPos
            ]);
            llSleep(0.6);
            llRegionSayTo(childId, gDeployChannel, initMsg);
            llOwnerSay("[RentalBox] Deployed " + newCode + " -> " + (string)targetPos);
            gCurrentCloneIdx++;
            rezNextClone();
        }
    }

    changed(integer change) {
        if (change & CHANGED_INVENTORY) {
            loadConfig();
        }
        if (change & CHANGED_REGION_START) {
            sendHeartbeat();
        }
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
                    if (k == "API_BASE") gApiBase = v;
                    else if (k == "UNIT_CODE") gUnitCode = v;
                    else if (k == "SHARED_SECRET") gSharedSecret = v;
                    else if (k == "HEARTBEAT_INTERVAL") gHeartbeatInterval = (float)v;
                }
            }
            gNotecardLine++;
            gNotecardQueryId = llGetNotecardLine(CONFIG_NOTECARD, gNotecardLine);
        } else {
            if (gHeartbeatInterval < 15.0) gHeartbeatInterval = 60.0;
            applyDescOverride();
            llOwnerSay("[RentalBox] Config loaded for unit " + gUnitCode);
            llRequestPermissions(llGetOwner(), PERMISSION_DEBIT);
            sendHeartbeat();
            pollDeployCommands();
            llSetTimerEvent(gHeartbeatInterval);
        }
    }

    run_time_permissions(integer perm) {
        if (perm & PERMISSION_DEBIT) {
            llOwnerSay("[RentalBox] PERMISSION_DEBIT granted (auto-refund enabled for rejected payments).");
        }
    }

    timer() {
        sendHeartbeat();
        pollDeployCommands();
    }

    money(key id, integer amount) {
        gLastPayerId = id;
        gLastPaidAmount = amount;
        integer ts = llGetUnixTime();
        string txId = "sl_" + gUnitCode + "_" + (string)ts + "_" + llGetSubString((string)llGenerateKey(), 0, 7);
        string payerName = llKey2Name(id);
        string sig = makeSignature([(string)ts, gUnitCode, txId, (string)id, (string)amount]);

        string payload = llList2Json(JSON_OBJECT, [
            "tx_id", txId,
            "unit_code", gUnitCode,
            "payer_uuid", (string)id,
            "payer_name", payerName,
            "amount_linden", amount,
            "timestamp", ts,
            "signature", sig
        ]);

        llInstantMessage(id, "Processing your L$" + (string)amount + " payment for " + gUnitCode + "...");
        gPaymentReqId = llHTTPRequest(
            gApiBase + "/api/v1/sl/payment",
            [HTTP_METHOD, "POST", HTTP_MIMETYPE, "application/json", HTTP_BODY_MAXLENGTH, 8192],
            payload
        );
    }

    touch_start(integer total_number) {
        key toucher = llDetectedKey(0);
        llListenRemove(gListenHandle);
        gListenHandle = llListen(gDialogChannel, "", toucher, "");

        if (toucher == llGetOwner()) {
            llDialog(toucher, "RentalBox Owner Menu (" + gUnitCode + ")", ["Sync Now", "Status Info", "Reset Box"], gDialogChannel);
        } else if ((string)toucher == gCurrentTenantUuid) {
            llDialog(toucher, "Tenant Menu (" + gUnitCode + ")\nBuy Extra Prims (prorated by remaining hours) or manage friends.", ["Status Info", "Buy Extra Prims", "Invite Friend", "Remove Friend", "Group Invite"], gDialogChannel);
        } else if (llListFindList(gCoTenantUuids, [(string)toucher]) != -1) {
            llDialog(toucher, "Co-Tenant Menu (" + gUnitCode + ")\nYou can buy Extra Prims (prorated by remaining hours) or request a Group Invite.", ["Status Info", "Buy Extra Prims", "Group Invite"], gDialogChannel);
        } else {
            llInstantMessage(toucher, "Unit " + gUnitCode + " | Price: L$" + (string)gPricePerWeek + "/week | Status: " + gCurrentStatus + ". Right-click -> Pay to rent.");
        }
    }

    listen(integer channel, string name, key id, string msg) {
        if (channel != gDialogChannel) {
            if (llGetOwnerKey(id) != llGetOwner()) return;
            if (llJsonGetValue(msg, ["cmd"]) == "INIT_CLONE") {
                llListenRemove(gCloneListenHandle);
                string newCode = llJsonGetValue(msg, ["unit_code"]);
                string newLabel = llJsonGetValue(msg, ["unit_label"]);
                if (newLabel == JSON_INVALID || newLabel == "") newLabel = newCode;
                vector targetPos = (vector)llJsonGetValue(msg, ["target_pos"]);
                llSetObjectDesc("UNIT=" + newCode + ";LABEL=" + newLabel);
                llSetObjectName("Rental Box " + newLabel);
                llSetRegionPos(targetPos);
                gUnitCode = newCode;
                loadConfig();
            }
            return;
        }
        if (msg == "Sync Now") {
            sendHeartbeat();
            llInstantMessage(id, "Synced " + gUnitCode + " with cloud.");
        } else if (msg == "Reset Box" && id == llGetOwner()) {
            llResetScript();
        } else if (msg == "Status Info") {
            string lmInfo = "";
            if (gUnitSlurl != "") lmInfo = " | Skybox Landmark: " + gUnitSlurl;
            llInstantMessage(id, "Unit: " + gUnitCode + " | Status: " + gCurrentStatus + " | Tenant: " + gCurrentTenantName + lmInfo);
        } else if ((msg == "Invite Friend" || msg == "Add Co-Tenant") && (string)id == gCurrentTenantUuid) {
            gPendingAction = "add";
            llTextBox(id, "Enter your friend's Avatar UUID to invite to the Group:", gDialogChannel);
            return;
        } else if ((msg == "Remove Friend" || msg == "Remove Co-Tenant") && (string)id == gCurrentTenantUuid) {
            gPendingAction = "remove";
            llTextBox(id, "Enter the Avatar UUID to remove & eject from the Group:", gDialogChannel);
            return;
        } else if (msg == "Buy Extra Prims") {
            gPendingAction = "buy_extra_prims";
            llTextBox(id, "Enter the number of Extra Prims you want to add (e.g. 50):", gDialogChannel);
            return;
        } else if (gPendingAction == "buy_extra_prims") {
            integer reqPrims = (integer)llStringTrim(msg, STRING_TRIM);
            gPendingAction = "";
            if (reqPrims <= 0) {
                llInstantMessage(id, "Please enter a valid positive number of prims.");
                llListenRemove(gListenHandle);
                return;
            }
            gExtraPrimActor = id;
            integer ts = llGetUnixTime();
            string sig = makeSignature([(string)ts, gUnitCode, (string)id, (string)reqPrims, "extra_prims"]);
            string payload = llList2Json(JSON_OBJECT, [
                "unit_code", gUnitCode,
                "actor_uuid", (string)id,
                "extra_prims", reqPrims,
                "timestamp", ts,
                "signature", sig
            ]);
            gExtraPrimReqId = llHTTPRequest(
                gApiBase + "/api/v1/sl/extra-prims/quote",
                [HTTP_METHOD, "POST", HTTP_MIMETYPE, "application/json", HTTP_BODY_MAXLENGTH, 4096],
                payload
            );
            llInstantMessage(id, "Calculating prorated Extra Prims price...");
        } else if (msg == "Group Invite") {
            integer ts = llGetUnixTime();
            string sig = makeSignature([(string)ts, gUnitCode, (string)id, "reinvite"]);
            string payload = llList2Json(JSON_OBJECT, [
                "unit_code", gUnitCode,
                "actor_uuid", (string)id,
                "timestamp", ts,
                "signature", sig
            ]);
            gReinviteReqId = llHTTPRequest(
                gApiBase + "/api/v1/sl/reinvite",
                [HTTP_METHOD, "POST", HTTP_MIMETYPE, "application/json", HTTP_BODY_MAXLENGTH, 4096],
                payload
            );
            llInstantMessage(id, "Requesting a fresh Group Invitation from the Group Bot...");
        } else if (gPendingAction != "" && (string)id == gCurrentTenantUuid) {
            string targetUuid = llStringTrim(msg, STRING_TRIM);
            integer ts = llGetUnixTime();
            string sig = makeSignature([(string)ts, gUnitCode, (string)id, gPendingAction, targetUuid]);
            string payload = llList2Json(JSON_OBJECT, [
                "unit_code", gUnitCode,
                "actor_uuid", (string)id,
                "action", gPendingAction,
                "target_uuid", targetUuid,
                "target_name", targetUuid,
                "timestamp", ts,
                "signature", sig
            ]);
            gPendingAction = "";
            gCoTenantReqId = llHTTPRequest(
                gApiBase + "/api/v1/sl/co-tenant",
                [HTTP_METHOD, "POST", HTTP_MIMETYPE, "application/json", HTTP_BODY_MAXLENGTH, 8192],
                payload
            );
        }
        llListenRemove(gListenHandle);
    }

    http_response(key request_id, integer status, list metadata, string body) {
        if (request_id == gHeartbeatReqId) {
            if (status == 200) {
                applyCloudState(body);
            } else {
                llSetText("RentalBox Sync Error (" + (string)status + ")", <1.0, 0.2, 0.2>, 1.0);
            }
        } else if (request_id == gPaymentReqId) {
            if (status == 200) {
                applyCloudState(body);
                string msg = llJsonGetValue(body, ["message"]);
                string lmNote = "";
                if (gUnitSlurl != "") lmNote = " | Teleport to your Skybox: " + gUnitSlurl;
                llInstantMessage(gLastPayerId, "Payment confirmed for " + gUnitCode + "! " + msg + lmNote);
                llOwnerSay("[RentalBox] Payment L$" + (string)gLastPaidAmount + " from " + llKey2Name(gLastPayerId) + " -> " + msg);
            } else {
                string detail = llJsonGetValue(body, ["detail"]);
                if (detail == JSON_INVALID) detail = "Payment rejected (" + (string)status + ")";
                llInstantMessage(gLastPayerId, "Rental payment failed: " + detail);
                if (llGetPermissions() & PERMISSION_DEBIT) {
                    llGiveMoney(gLastPayerId, gLastPaidAmount);
                    llInstantMessage(gLastPayerId, "L$" + (string)gLastPaidAmount + " has been automatically refunded.");
                }
            }
        } else if (request_id == gCoTenantReqId) {
            if (status == 200) {
                applyCloudState(body);
                string cMsg = llJsonGetValue(body, ["message"]);
                llOwnerSay("[RentalBox] " + cMsg);
            }
        } else if (request_id == gReinviteReqId) {
            if (status == 200) {
                llOwnerSay("[RentalBox] Group invite dispatched by Group Bot.");
            }
        } else if (request_id == gDeployPollReqId) {
            if (status == 200 && llJsonGetValue(body, ["has_job"]) == JSON_TRUE) {
                string mName = llJsonGetValue(body, ["master_name"]);
                if (mName != JSON_INVALID && mName != "") {
                    llSetObjectName("Rental Box " + mName);
                }
                string clonesJson = llJsonGetValue(body, ["clones"]);
                if (clonesJson != JSON_INVALID && clonesJson != JSON_NULL) {
                    gPendingCloneSpecs = llJson2List(clonesJson);
                    gCurrentCloneIdx = 0;
                    llOwnerSay("[RentalBox] Received vertical replication job (" + (string)llGetListLength(gPendingCloneSpecs) + " clones). Starting...");
                    rezNextClone();
                }
            }
        } else if (request_id == gExtraPrimReqId) {
            if (status == 200) {
                integer cost = (integer)llJsonGetValue(body, ["cost_linden"]);
                string qMsg = llJsonGetValue(body, ["message"]);
                llSetPayPrice(cost, [cost, gPricePerWeek, gPricePerWeek * 2, gPricePerWeek * 4]);
                llInstantMessage(gExtraPrimActor, "[Extra Prims Quote] " + qMsg + ". Right-click this box -> Pay L$" + (string)cost + " now!");
            } else {
                string err = llJsonGetValue(body, ["detail"]);
                if (err == JSON_INVALID) err = "Quote failed (" + (string)status + ")";
                llInstantMessage(gExtraPrimActor, "[Extra Prims Error] " + err);
            }
        }
    }
}
