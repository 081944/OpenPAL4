package org.pal4.port;

import static org.junit.Assert.*;
import org.junit.Test;

public class FieldButtonsTest {
    @Test public void chestAndMultipleRewardsPreserveArtworkButBlockTaps() {
        MapPanel.FieldButtons buttons = new MapPanel.FieldButtons();
        int allowed = 0x7ff & ~(1 << 4); // All except crafting.
        buttons.update(allowed, true);
        assertTrue(buttons.enabled(1));
        for (int frame = 0; frame < 40; ++frame) {
            assertEquals(frame == 0, buttons.update(-1, false));
            assertTrue(buttons.hasPortrait());
            for (int action = 1; action <= 11; ++action) {
                assertEquals(action != 5, buttons.visible(action));
                assertFalse(buttons.enabled(action));
            }
        }
        assertTrue(buttons.update(allowed, false));
        assertTrue(buttons.enabled(11));
        assertFalse(buttons.enabled(5));
    }

    @Test public void realRestrictionsAndSceneChangesReplaceTheHeldLayout() {
        MapPanel.FieldButtons buttons = new MapPanel.FieldButtons();
        buttons.update(0x7ff, false);
        buttons.update(-1, false);
        buttons.update(1, false);
        assertTrue(buttons.enabled(1));
        assertFalse(buttons.visible(11));
        buttons.update(0, false);
        assertFalse(buttons.hasPortrait());
        buttons.update(0x7ff, false);
        buttons.update(-1, true);
        assertFalse(buttons.hasPortrait());
        assertFalse(buttons.visible(1));
        assertFalse(buttons.enabled(1));
    }
}
