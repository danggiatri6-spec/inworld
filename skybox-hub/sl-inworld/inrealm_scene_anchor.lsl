// ============================================================================
// InRealm Scene Anchor Script (LSL)
// 将此脚本放入每一个需要被 Rezz Box 生成的场景根物体（Root Prim）中。
// 收到 Rezz Box 下发的 INREALM_DEREZ 指令后自动执行 llDie() 销毁自身。
// ============================================================================

integer gDerezChannel = 0;
integer gListenHandle = 0;

default {
    on_rez(integer start_param) {
        if (start_param == 0) {
            // Manually rezzed by owner for editing: do not auto-derez
            return;
        }
        gDerezChannel = start_param;
        llListenRemove(gListenHandle);
        gListenHandle = llListen(gDerezChannel, "", NULL_KEY, "INREALM_DEREZ");
    }

    listen(integer channel, string name, key id, string message) {
        // Security: only accept derez commands from objects owned by the same owner
        if (llGetOwnerKey(id) != llGetOwner()) return;
        if (message == "INREALM_DEREZ") {
            llDie();
        }
    }
}
