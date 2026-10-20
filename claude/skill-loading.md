# Apply skills throughout the task

Before acting, choose the workflow for the requested result using the authority
policy's skill-selection rules. Invoke that skill and any needed supporting
skills through the Skill tool. Reassess when the task changes. Follow required
supporting references.

Use Claude Code's registered skill names and native loader. If it reports that
a skill is already loaded, apply those instructions. Report loading failures
accurately. Respect skills configured for manual invocation.

Apply the authority policy's standing `unslop` and `technical-writing` references
through its hook and file-reading rules. Their manual-only commands do not need
automatic Skill tool invocation for the writing standards to apply.

The UserPromptSubmit hook supplies the current unslop writing reference on every
prompt. If the hook has not supplied it, read its registered SKILL.md directly.
Apply its rules to responses and authored text, including text passed to tools.
Review the actual draft before sending or publishing it. Reading the instructions
does not count as reviewing the draft.
