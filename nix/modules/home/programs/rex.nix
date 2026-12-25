{
  inputs,
  lib,
  pkgs,
  config,
  ...
}:
let
  skill = pkgs.runCommand "rex-skill" { } ''
    export HOME="$TMPDIR/home"
    export XDG_CONFIG_HOME="$HOME/.config"
    mkdir -p "$HOME"
    ${lib.getExe config.programs.rex.package} --autostart=false skill setup \
      --agent claude --agent codex
    mkdir -p "$out"
    cp "$HOME/.agents/skills/rex/SKILL.md" "$out/SKILL.md"
    cmp "$HOME/.claude/skills/rex/SKILL.md" "$out/SKILL.md"
  '';

  zshCompletion = pkgs.runCommand "rex-zsh-completion" { } ''
    mkdir -p "$out/share/zsh/site-functions"
    ${lib.getExe config.programs.rex.package} --autostart=false completion zsh \
      > "$out/share/zsh/site-functions/_rex"
  '';
in
{
  imports = [ inputs.rex.homeManagerModules.default ];

  home = {
    packages = [ zshCompletion ];

    file = lib.genAttrs [ ".agents/skills/rex" ".claude/skills/rex" ] (_: {
      source = skill;
      force = true;
    });

    activation.rexAgentHooks =
      lib.hm.dag.entryAfter
        [
          "linkGeneration"
          "claudeCodeConfig"
          "codexMutableConfig"
        ]
        ''
          run ${lib.getExe config.programs.rex.package} --autostart=false skill setup \
            --agent claude --agent codex
        '';
  };

  programs.rex = {
    enable = true;
    sshGuard = false;
    config = ''
      rex.action{
        name = "catppuccin_mocha",
        title = "Apply Catppuccin Mocha",
        category = "Appearance",
        run = function()
          rex.client.queue("client.appearance.switch_mode", { mode = "dark" })
          rex.client.queue("client.theme.import", {
            path = "${../../../../dotfiles/rex/Catppuccin-Mocha}",
          })
        end,
      }

      local function pane_leaves(node, out)
        if node.split then
          pane_leaves(node.split.before, out)
          pane_leaves(node.split.after, out)
        elseif node.block_id then
          out[#out + 1] = node.block_id
        end
        return out
      end

      rex.action{
        name = "pane_goto",
        title = "Go to Pane",
        category = "Pane",
        args = {
          type = "object",
          properties = { index = { type = "integer", minimum = 1 } },
          required = { "index" },
        },
        run = function(ctx, args)
          local view = rex.call("session.view", { session_id = ctx.session_id })
          for _, window in ipairs(view.windows or {}) do
            if window.window_id == view.active_window_id then
              for _, layer in ipairs(window.layers or {}) do
                if layer.kind == "tiled" and layer.layout then
                  local block = pane_leaves(layer.layout, {})[args.index]
                  if block then
                    rex.call("session.focus_block", {
                      session_id = ctx.session_id,
                      block_id = block,
                    })
                  end
                  return block
                end
              end
            end
          end
        end,
      }

      rex.bind("ctrl+shift+k", "client.tab.previous")
      rex.bind("ctrl+shift+j", "client.tab.next")
      rex.bind("ctrl+shift+h", "pane.focus_previous")
      rex.bind("ctrl+shift+l", "pane.focus_next")
      rex.bind("ctrl+shift+z", "pane.zoom")
      rex.bind("ctrl+shift+f", "pane.zoom")
      rex.bind("cmd+t", "client.tab.new")
      rex.bind("cmd+k", "pane.send_key", { key = "ctrl+l" })
      rex.bind("cmd+shift+k", "com.superlogical.terminal.clear")
      for i = 1, 9 do
        rex.bind("cmd+" .. i, "pane_goto", { index = i })
        rex.bind("ctrl+shift+" .. i, "client.tab.goto", { index = i })
      end
      rex.bind("cmd+enter", "pane.split", { direction = "right" })
      rex.bind("cmd+shift+enter", "pane.split", { direction = "down" })

      rex.bind("ctrl+alt+h", "pane.focus_previous")
      rex.bind("ctrl+alt+l", "pane.focus_next")
      rex.bind("ctrl+alt+j", "client.tab.next")
      rex.bind("ctrl+alt+k", "client.tab.previous")
      rex.bind("ctrl+alt+t", "client.tab.new")
      rex.bind("ctrl+alt+v", "pane.split", { direction = "right" })
      rex.bind("ctrl+alt+shift+v", "pane.split", { direction = "down" })
      rex.bind("ctrl+alt+z", "pane.zoom")
      rex.bind("ctrl+alt+b", "pane.balance")
      rex.bind("ctrl+alt+shift+t", "client.tab.close")
      rex.bind("ctrl+alt+x", "pane.close")
      rex.bind("ctrl+alt+f", "client.palette.toggle")
      rex.bind("ctrl+alt+s", "session.switch")
      for i = 1, 9 do
        rex.bind("ctrl+alt+" .. i, "client.tab.goto", { index = i })
      end
      for key, direction in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
        rex.bind("ctrl+alt+shift+" .. key, "pane.focus", { direction = direction })
        rex.bind("ctrl+alt+cmd+" .. key, "pane.resize", { direction = direction })
      end
    '';
  };

  programs.zsh.initContent = lib.mkAfter ''
    if [[ -n "$REX_BIN_DIR" ]]; then
      export PATH="$REX_BIN_DIR:$PATH"
    fi
  '';
}
