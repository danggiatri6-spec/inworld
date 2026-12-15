// ============================================================================
// InRealm Standalone Skybox Presence Sensor (LSL)
// 可选独立传感器脚本：当 Rezz Box 放在门口、而你想把感应中心放在 Skybox 正中央时使用。
// 将此物体与 Rezz Box Link 在一起即可通过 llMessageLinked(LINK_SET, 302, ...) 联动。
// ============================================================================

vector  BOX_HALF_SIZE = <24.0, 24.0, 15.0>;
float   SCAN_INTERVAL = 5.0;
float   DEREZ_DELAY   = 30.0;

integer gWasOccupied  = FALSE;
integer gEmptySince   = 0;

integer isInside(vector avPos) {
    vector diff = avPos - llGetPos();
    return (
        llFabs(diff.x) <= BOX_HALF_SIZE.x &&
        llFabs(diff.y) <= BOX_HALF_SIZE.y &&
        llFabs(diff.z) <= BOX_HALF_SIZE.z
    );
}

default {
    state_entry() {
        llSetTimerEvent(SCAN_INTERVAL);
    }

    timer() {
        list agents = llGetAgentList(AGENT_LIST_PARCEL, []);
        integer i;
        integer found = FALSE;
        for (i = 0; i < llGetListLength(agents); ++i) {
            list det = llGetObjectDetails(llList2Key(agents, i), [OBJECT_POS]);
            if (llGetListLength(det) > 0 && isInside(llList2Vector(det, 0))) {
                found = TRUE;
                jump done_scan;
            }
        }
        @done_scan;

        integer now = llGetUnixTime();
        if (found) {
            gEmptySince = 0;
            if (!gWasOccupied) {
                gWasOccupied = TRUE;
                llMessageLinked(LINK_SET, 302, "SENSOR_OCCUPIED", NULL_KEY);
            }
        } else {
            if (gWasOccupied) {
                if (gEmptySince == 0) {
                    gEmptySince = now;
                } else if ((now - gEmptySince) >= (integer)DEREZ_DELAY) {
                    gWasOccupied = FALSE;
                    gEmptySince = 0;
                    llMessageLinked(LINK_SET, 302, "SENSOR_EMPTY", NULL_KEY);
                }
            }
        }
    }
}
