package org.powernukkitx;

import org.powernukkitx.config.category.gameplay.OffhandSettings;

import java.util.function.Predicate;

/**
 * Central, null-safe accessor for the server-side Off-hand Parity feature
 * toggles declared in {@code pnx.yml} under
 * {@code settings.gameplay-settings.offhand}.
 *
 * <p>Before the server is fully initialized ({@link Server#getInstance()} is
 * {@code null}) every method returns {@code false}, so callers can safely ask
 * for the current state at any point during startup.
 */
public final class OffhandFeature {

    private OffhandFeature() {
    }

    /**
     * Master switch for the whole offhand feature set. When disabled, no
     * offhand behavior is applied and the {@code offhand_parity} experiment is
     * not advertised to clients.
     */
    public static boolean isEnabled() {
        return probe(OffhandSettings::enableOffhand);
    }

    /**
     * Right-click (use button) shield blocking with a shield in the offhand.
     */
    public static boolean isRightClickShieldEnabled() {
        return probe(OffhandSettings::enableRightClickShield);
    }

    /**
     * Swap main-hand &harr; off-hand via the Bedrock swap control (F key /
     * controller left face button).
     */
    public static boolean isSwapHandsEnabled() {
        return probe(OffhandSettings::enableSwapHands);
    }

    /**
     * Placing and using vanilla items from the offhand (injects
     * {@code minecraft:allow_off_hand} for vanilla items).
     */
    public static boolean isOffhandPlacementEnabled() {
        return probe(OffhandSettings::enableOffhandPlacement);
    }

    private static boolean probe(Predicate<OffhandSettings> predicate) {
        Server server = Server.getInstance();
        if (server == null || server.getSettings() == null) {
            return false;
        }
        var offhand = server.getSettings().gameplaySettings().offhand();
        return offhand != null && predicate.test(offhand);
    }
}
