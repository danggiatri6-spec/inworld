// ============================================================================
// InRealm Parcel Prim Counter (LSL)
// Place one per parcel. Periodically scans llGetParcelPrimOwners(llGetPos()),
// reports per-avatar prim usage to /api/v1/sl/prim-report, and lets the backend
// sum Primary Tenant + Co-Tenants prims.
//
// When usage > prim_allowance:
//   - Backend instructs Group Bot to move Tenant + Friends into No-Rez Role
//   - This script sends an instant warning IM to all affected avatars
// When usage drops back <= prim_allowance:
//   - Backend instructs Group Bot to restore them to the normal Tenant Role
//   - This script sends a confirmation IM
//
// NOTE: On Group-owned land, DEED this object to the land group so
//       llGetParcelPrimOwners() has permission to read all parcel prim owners.
// ============================================================================

string  CONFIG_NOTECARD = "inrealm_prim_counter_config";
string  gApiBase        = "";
string  gSharedSecret   = "";
float   gScanInterval   = 15.0;

key     gNotecardQuery  = NULL_KEY;
integer gNotecardLine   = 0;
key     gReportReqId    = NULL_KEY;

string makeSignature(string tsStr, string parcelUuid) {
    return llSHA256String(gSharedSecret + ":" + tsStr + ":" + parcelUuid + ":prim_report");
}

scanAndReportPrims() {
    if (gApiBase == "" || gSharedSecret == "") return;

    vector pos = llGetPos();
    list pDet = llGetParcelDetails(pos, [PARCEL_DETAILS_ID, PARCEL_DETAILS_NAME]);
    string parcelUuid = llList2String(pDet, 0);
    string regionName = llGetRegionName();

    // Strided list: [owner_key, prim_count, owner_key, prim_count, ...]
    list primOwners = llGetParcelPrimOwners(pos);
    integer len = llGetListLength(primOwners);

    list jsonPairs = [];
    integer totalParcelPrims = 0;
    integer i;
    for (i = 0; i < len; i += 2) {
        string ownerKey = (string)llList2Key(primOwners, i);
        integer count = llList2Integer(primOwners, i + 1);
        totalParcelPrims += count;
        jsonPairs += [ownerKey, count];
    }

    string usageJson = "{}";
    if (llGetListLength(jsonPairs) > 0) {
        usageJson = llList2Json(JSON_OBJECT, jsonPairs);
    }

    integer ts = llGetUnixTime();
    string sig = makeSignature((string)ts, parcelUuid);

    string payload = llList2Json(JSON_OBJECT, [
        "parcel_uuid", parcelUuid,
        "region_name", regionName,
        "usage_by_owner", usageJson,
        "timestamp", ts,
        "signature", sig
    ]);

    llSetText(
        "InRealm Prim Counter\nParcel Total: " + (string)totalParcelPrims + " Prims\nSyncing with cloud...",
        <0.4, 0.8, 1.0>,
        1.0
    );

    gReportReqId = llHTTPRequest(
        gApiBase + "/api/v1/sl/prim-report",
        [HTTP_METHOD, "POST", HTTP_MIMETYPE, "application/json", HTTP_BODY_MAXLENGTH, 8192],
        payload
    );
}

loadConfig() {
    gApiBase = "";
    gSharedSecret = "";
    gNotecardLine = 0;
    if (llGetInventoryType(CONFIG_NOTECARD) != INVENTORY_NOTECARD) {
        llSetText("MISSING NOTECARD: " + CONFIG_NOTECARD, <1.0, 0.2, 0.2>, 1.0);
        return;
    }
    gNotecardQuery = llGetNotecardLine(CONFIG_NOTECARD, gNotecardLine);
}

default {
    state_entry() {
        loadConfig();
    }

    on_rez(integer start_param) {
        llResetScript();
    }

    changed(integer change) {
        if (change & CHANGED_INVENTORY) loadConfig();
    }

    dataserver(key query_id, string data) {
        if (query_id != gNotecardQuery) return;
        if (data != EOF) {
            string line = llStringTrim(data, STRING_TRIM);
            if (line != "" && llGetSubString(line, 0, 0) != "#") {
                integer eq = llSubStringIndex(line, "=");
                if (eq > 0) {
                    string k = llStringTrim(llGetSubString(line, 0, eq - 1), STRING_TRIM);
                    string v = llStringTrim(llGetSubString(line, eq + 1, -1), STRING_TRIM);
                    if (k == "API_BASE") gApiBase = v;
                    else if (k == "SHARED_SECRET") gSharedSecret = v;
                    else if (k == "SCAN_INTERVAL") gScanInterval = (float)v;
                }
            }
            gNotecardLine++;
            gNotecardQuery = llGetNotecardLine(CONFIG_NOTECARD, gNotecardLine);
        } else {
            if (gScanInterval < 10.0) gScanInterval = 15.0;
            llSetTimerEvent(gScanInterval);
            scanAndReportPrims();
        }
    }

    timer() {
        scanAndReportPrims();
    }

    touch_start(integer total_number) {
        if (llDetectedKey(0) == llGetOwner()) {
            llOwnerSay("[Prim Counter] Running manual prim scan...");
            scanAndReportPrims();
        }
    }

    http_response(key request_id, integer status, list metadata, string body) {
        if (request_id != gReportReqId) return;
        if (status != 200) {
            llSetText("Prim Counter Sync Error (" + (string)status + ")", <1.0, 0.25, 0.25>, 1.0);
            return;
        }

        integer checked = (integer)llJsonGetValue(body, ["checked_units"]);
        integer over = (integer)llJsonGetValue(body, ["over_limit_units"]);

        vector col = <0.2, 0.9, 0.45>;
        if (over > 0) col = <1.0, 0.35, 0.2>;
        llSetText(
            "InRealm Prim Counter [ONLINE]\n" +
            "Monitored Units: " + (string)checked + "\n" +
            "Over-Limit Units: " + (string)over,
            col,
            1.0
        );

        // 1. Immediately execute pending_returns (lease_expired / lease_terminated -> return ALL objects)
        string pendingJson = llJsonGetValue(body, ["pending_returns"]);
        if (pendingJson != JSON_INVALID && pendingJson != JSON_NULL) {
            list pList = llJson2List(pendingJson);
            integer pi;
            for (pi = 0; pi < llGetListLength(pList); ++pi) {
                string pObj = llList2String(pList, pi);
                key targetAv = (key)llJsonGetValue(pObj, ["target_uuid"]);
                string pUnit = llJsonGetValue(pObj, ["unit_code"]);
                string pReason = llJsonGetValue(pObj, ["reason"]);
                if (targetAv != NULL_KEY) {
                    llReturnObjectsByOwner(targetAv, OBJECT_RETURN_PARCEL);
                    string rMsg = "[Lease Ended] Your lease on Unit " + pUnit
                        + " has ended (" + pReason + "). All of your objects on this parcel have been returned to your inventory.";
                    llInstantMessage(targetAv, rMsg);
                    llOwnerSay("[Auto Return] Returned all objects for " + (string)targetAv + " on " + pUnit + " (" + pReason + ")");
                }
            }
        }

        // 2. Notify tenants & friends whose role just changed or exceeded 24h prim grace
        string alertsJson = llJsonGetValue(body, ["alerts"]);
        if (alertsJson == JSON_INVALID || alertsJson == JSON_NULL) return;

        list alerts = llJson2List(alertsJson);
        integer i;
        for (i = 0; i < llGetListLength(alerts); ++i) {
            string aObj = llList2String(alerts, i);
            string action = llJsonGetValue(aObj, ["action"]);
            if (action == "return_objects") {
                string uCode = llJsonGetValue(aObj, ["unit_code"]);
                string used = llJsonGetValue(aObj, ["used_prims"]);
                string limit = llJsonGetValue(aObj, ["prim_allowance"]);
                string targetsJson = llJsonGetValue(aObj, ["return_targets"]);
                list targets = llJson2List(targetsJson);
                integer k;
                for (k = 0; k < llGetListLength(targets); ++k) {
                    key targetOwner = (key)llList2String(targets, k);
                    if (targetOwner != NULL_KEY) {
                        llReturnObjectsByOwner(targetOwner, OBJECT_RETURN_PARCEL);
                        llInstantMessage(
                            targetOwner,
                            "[Auto Return] Unit " + uCode + " exceeded prim limit (" + used + "/" + limit
                            + ") for over 24 hours. Your objects on this parcel have been returned (friends' objects are returned first)."
                        );
                    }
                }
            } else if (action == "restricted" || action == "restored") {
                string uCode = llJsonGetValue(aObj, ["unit_code"]);
                string used = llJsonGetValue(aObj, ["used_prims"]);
                string limit = llJsonGetValue(aObj, ["prim_allowance"]);
                string uuidsJson = llJsonGetValue(aObj, ["affected_uuids"]);
                list uuids = llJson2List(uuidsJson);

                string msg = "";
                if (action == "restricted") {
                    msg = "[Prim Limit Exceeded] Unit " + uCode + " is using " + used + "/" + limit
                        + " prims (tenant + friends combined). You have been moved to the No-Rez group role until excess objects are removed.";
                } else {
                    msg = "[Prim Limit Restored] Unit " + uCode + " is now within limit (" + used + "/" + limit
                        + " prims). Your normal rez permissions have been restored!";
                }

                integer j;
                for (j = 0; j < llGetListLength(uuids); ++j) {
                    key targetAv = (key)llList2String(uuids, j);
                    if (targetAv != NULL_KEY) {
                        llInstantMessage(targetAv, msg);
                    }
                }
            }
        }
    }
}
