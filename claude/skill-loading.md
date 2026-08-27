# Load skills for each turn

Claude Code keeps an invoked skill's content in the conversation and does not
read its `SKILL.md` again on later turns. Do not rely on that cached copy.

For each user turn:

1. Identify every applicable skill before you act. A skill applies when the
   user names it or when the task matches its description.
2. Classify each skill by the source that Claude Code registered. Do not assume
   that every skill has a file. Do not classify a skill by its name.
   - If Claude Code identifies the source as bundled, built-in, or otherwise
     runtime-provided, treat the skill as runtime-provided. Do not search the
     filesystem for a `SKILL.md`.
   - For a personal skill, use
     `~/.claude/skills/<skill-name>/SKILL.md`.
   - For a project skill, use the matching
     `.claude/skills/<skill-name>/SKILL.md` from the current project, an
     applicable parent, or the active nested directory.
   - Plugin skills use the name `plugin-name:skill-name`. For an installed
     plugin, read `~/.claude/plugins/installed_plugins.json`, select the active
     record for `plugin-name`, and use that record's `installPath`. Search only
     inside that plugin root for the `SKILL.md` whose frontmatter `name` or
     parent directory matches `skill-name`. Claude Code runs the cached copy at
     `installPath`, not a same-named marketplace checkout. For a session-local
     plugin, search its registered plugin root instead.
   - If Claude Code provides an exact source path in the skill metadata, use
     that path.
   - If no file-backed source exists after checking the registered metadata and
     the applicable locations above, treat the skill as runtime-provided. Do
     not inspect the Claude Code executable for embedded prompt text.
3. For a file-backed skill, read the resolved `SKILL.md` in full. Read it even if you
   invoked or read the same skill earlier in this session.
4. For a runtime-provided skill, invoke it through Claude Code's native Skill
   mechanism for the current turn and follow the prompt that Claude Code
   injects. If Claude Code reports that the skill is already loaded, use the
   injected instructions already in the conversation. Do not claim that you
   reread a file that does not exist.
5. Follow the current instructions for the whole turn. If a file-backed skill points to
   another instruction file that the task requires, read that file before you
   act.

The native skill invocation still provides discovery and slash commands. The
explicit read keeps file-backed skill instructions fresh for the current turn.
