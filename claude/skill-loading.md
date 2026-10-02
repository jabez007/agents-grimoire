# Apply skills throughout the task

Before acting, identify every applicable skill from the available descriptions
and invoke each through the Skill tool. Apply all matching skills together.
Reassess when the task changes. Follow required supporting references.

Use Claude Code's registered skill names and native loader. If it reports that
a skill is already loaded, apply those instructions. Report loading failures
accurately. Respect skills configured for manual invocation.

The `tdd` skill defers refactoring to a `code-review` skill. That skill isn't
installed, and Claude Code's built-in `/code-review` command is not it. Read the
reference as the review stage. Under `forge-master`, that is `paranoid-reviewer`.
Otherwise, refactor in a separate pass after the tests pass.

The UserPromptSubmit hook supplies the current unslop skill on every prompt.
If the hook has not supplied it, invoke unslop through the Skill tool.
Apply its complete review process to responses and authored text, including
text passed to tools. Review the actual draft before sending or publishing it.
Loading the instructions does not count as reviewing the draft.
