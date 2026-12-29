# Discord (Nixcord)
{ ... }:

{
  programs.nixcord = {
    enable = true;
    
    # Core framework settings
    discord.electron = {
      enable = true;
      clientMod = "vencord";
    };
    
    # Caelestia's "green" can come out yellow from some wallpapers, so keep
    # Discord's own status colours (the defaults the theme itself lists)
    quickCss = ''
      body {
        --online: #43a25a !important;
        --dnd: #d83a42 !important;
        --idle: #ca9654 !important;
        --streaming: #593695 !important;
        --offline: #83838b !important;
      }
    '';
    
    config = {
      useQuickCss = true;
      # Written by Caelestia, and follows its colours
      enabledThemes = [ "caelestia.theme.css" ];
      frameless = true; # Strip decoration borders off system graphical client structures

      # Declarative Plugin Activation Engine Flags
      plugins = {
        betterGifPicker.enable = true;
        gifPaste.enable = true;
        petpet.enable = true;
        imageZoom.enable = true;
        betterGifAltText.enable = true;
        callTimer.enable = true;
        copyEmojiMarkdown.enable = true;
        crashHandler.enable = true;
        disableCallIdle.enable = false;
        fixImagesQuality.enable = true;
        fixSpotifyEmbeds.enable = true;
        fullSearchContext.enable = true;
        gameActivityToggle.enable = true;
        greetStickerPicker.enable = true;
        mentionAvatars.enable = true;
        messageLogger.enable = true;
        noF1.enable = true;
        notificationVolume.enable = true;
        onePingPerDm.enable = true;
        openInApp.enable = true;
        silentTyping.enable = true;
        spotifyCrack.enable = true;
        translate.enable = true;
        volumeBooster.enable = true;
        voiceMessages.enable = true;
      };
    };
  };
}
