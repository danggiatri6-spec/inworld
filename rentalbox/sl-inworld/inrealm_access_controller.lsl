// ============================================================================
// InRealm SL Door / Skybox Access Controller (LSL)
// Polls /api/v1/sl/access-list and grants access to Owner + Tenant + Co-Tenants
// ============================================================================

string API_BASE = "https://your-rental-api.example.com";
string UNIT_CODE = "SKY-101";
string SHARED_SECRET = "dev-sl-shared-secret";
float  POLL_INTERVAL = 60.0;

key    gReqId = NULL_KEY;
list   gAllowedUuids = [];

pollAccessList() {
    integer ts = llGetUnixTime();
    string sig = llSHA256String(SHARED_SECRET + ":" + (string)ts + ":" + UNIT_CODE + ":access");
    string url = API_BASE + "/api/v1/sl/access-list?unit_code=" + llEscapeURL(UNIT_CODE)
        + "&timestamp=" + (string)ts
        + "&signature=" + sig;
    gReqId = llHTTPRequest(url, [HTTP_METHOD, "GET", HTTP_BODY_MAXLENGTH, 4096], "");
}

integer isAuthorized(key avatarId) {
    if (avatarId == llGetOwner()) return TRUE;
    return (llListFindList(gAllowedUuids, [(string)avatarId]) != -1);
}

default {
    state_entry() {
        pollAccessList();
        llSetTimerEvent(POLL_INTERVAL);
    }

    timer() {
        pollAccessList();
    }

    touch_start(integer num) {
        key av = llDetectedKey(0);
        if (isAuthorized(av)) {
            llRegionSayTo(av, 0, "[Access Granted] Welcome to " + UNIT_CODE + "!");
            // Trigger linked door / security orb via link message
            llMessageLinked(LINK_SET, 200, "DOOR_TOGGLE", av);
        } else {
            llRegionSayTo(av, 0, "[Access Denied] Only the active tenant or co-tenants may access " + UNIT_CODE + ".");
        }
    }

    http_response(key request_id, integer status, list metadata, string body) {
        if (request_id != gReqId || status != 200) return;
        string arrJson = llJsonGetValue(body, ["allowed_uuids"]);
        if (arrJson != JSON_INVALID) {
            gAllowedUuids = llJson2List(arrJson);
        }
    }
}
