// ============================================================================
// InRealm Landlord Parcel Inspector Helper (LSL)
// Drop into a prim on your parcel and touch to print Region, Parcel UUID,
// Prim limits, and a ready-to-paste SLURL for the RentalBox Admin Dashboard.
// ============================================================================

default {
    touch_start(integer total_number) {
        if (llDetectedKey(0) != llGetOwner()) return;
        vector pos = llGetPos();
        string region = llGetRegionName();
        list details = llGetParcelDetails(pos, [PARCEL_DETAILS_NAME, PARCEL_DETAILS_ID, PARCEL_DETAILS_AREA]);
        string parcelName = llList2String(details, 0);
        string parcelUuid = llList2String(details, 1);
        integer area = llList2Integer(details, 2);
        integer maxPrims = llGetParcelMaxPrims(pos, FALSE);
        integer usedPrims = llGetParcelPrimCount(pos, PARCEL_COUNT_TOTAL, FALSE);

        string slurl = "http://maps.secondlife.com/secondlife/" + llEscapeURL(region)
            + "/" + (string)((integer)pos.x) + "/" + (string)((integer)pos.y) + "/" + (string)((integer)pos.z);

        llOwnerSay("=== InRealm Parcel Info ===");
        llOwnerSay("Region: " + region);
        llOwnerSay("Parcel Name: " + parcelName);
        llOwnerSay("Parcel UUID: " + parcelUuid);
        llOwnerSay("Area: " + (string)area + " sqm | Prims: " + (string)usedPrims + " / " + (string)maxPrims);
        llOwnerSay("SLURL: " + slurl);
    }
}
