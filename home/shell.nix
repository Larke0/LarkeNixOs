# Git and the fish shell
{ ... }:

{
  # Declarative Git configuration for user tracking
  programs.git = {
    enable = true;
    settings.user.name = "Larke0";
    settings.user.email = "larke850@gmail.com";
  };

  # Fish Shell Configuration
  programs.fish = {
    enable = true;
    
    # Logic loaded into every interactive terminal session
    interactiveShellInit = ''
        # Initialize and load Starship prompt styling
        if type -q starship
            starship init fish | source

            # Enable transient prompt support (hides old prompts upon hitting enter
            # to maximize terminal vertical scannability)
            function starship_transient_prompt_func
                starship module character
            end
            enable_transience
        end

        # Mute the default greeting banner for a clean look
        set -g fish_greeting
    '';
    
    # Custom functions that behave like scripts but compile natively in shell memory
    functions = {
        # Restarts into the boot menu, to pick another kernel or an older version
        bootmenu = "systemctl reboot --boot-loader-menu=0";

        # Quick inline terminal calculator using SageMath
        calc = "sage -c \"print($argv)\"";

        # Single command to add, commit, and push /etc/nixos changes
        npush = ''
            if test (count $argv) -eq 0
                echo "Error: Please provide a commit message."
                echo "Usage: npush \"Your commit message here\""
                return 1
            end
            
            ngit add -A
            # $argv captures all the text you pass after the command
            ngit commit -m "$argv"
            ngit push
        '';

        # Single command to pull the latest /etc/nixos changes
        npull = ''
            echo "Pulling latest changes for /etc/nixos..."
            ngit pull
        '';
    }; 
    
    # Terminal shorthand commands mapped to long utilities
    shellAliases = {
      btw = "echo I use nixos, btw";
     

      zen-browser = "zen-twilight";
      zen = "zen-twilight";

      # Wrapper to handle system-level Git updates inside the restricted /etc/nixos profile utilizing your secure user SSH keys
      ngit = "sudo GIT_SSH_COMMAND='ssh -i /home/larke/.ssh/id_ed25519' git -C /etc/nixos";

      
    };
  };
}
