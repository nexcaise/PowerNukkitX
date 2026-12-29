package org.powernukkitx.config.category.gameplay;

import eu.okaeri.configs.OkaeriConfig;
import eu.okaeri.configs.annotation.Comment;
import lombok.Data;
import lombok.EqualsAndHashCode;
import lombok.experimental.Accessors;

/**
 * Server-side toggles for the Bedrock Off-hand Parity feature set (26.70+).
 *
 * <p>The master {@link #enableOffhand} switch controls whether the
 * {@code offhand_parity} experiment is advertised to clients and whether any
 * offhand behavior is applied server-side. The individual switches below let
 * you disable a single sub-feature while keeping the rest.
 */
@EqualsAndHashCode(callSuper = true)
@Data
@Accessors(fluent = true)
public class OffhandSettings extends OkaeriConfig {

    @Comment("pnx.settings.gameplay.offhand.enableOffhand")
    boolean enableOffhand = true;

    @Comment("pnx.settings.gameplay.offhand.enableRightClickShield")
    boolean enableRightClickShield = true;

    @Comment("pnx.settings.gameplay.offhand.enableSwapHands")
    boolean enableSwapHands = true;

    @Comment("pnx.settings.gameplay.offhand.enableOffhandPlacement")
    boolean enableOffhandPlacement = true;
}
