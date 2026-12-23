# Spec

A personal to-do app for one person on one Mac. Type a rough thought, get a clear task, see what matters today, and keep finished work in view.

## 1. Capture
- One text box at the top of the window. Return saves the task; Cmd+N focuses the box.
- A picker beside it sets the priority group. It remembers the last choice. Cmd+1 to Cmd+4 switch it.
- Saving never waits for Claude.

## 2. Priority groups
Every task is in exactly one group:
1. **Do now**: important and urgent.
2. **Plan**: important, not urgent.
3. **Quick**: urgent, not important.
4. **Later**: not important or urgent, but still needs doing.

Tasks move between groups by dragging or from the task's menu. Within a group they can be rearranged by dragging, or with Move up and Move down in the menu. New tasks go last.

## 3. Rewrite with Claude
- Happens only when the user clicks: one button per task, and **Rewrite all** for every active task not yet rewritten.
- Produces a clear title and a 1-2 sentence description. The description is left empty when the title already says everything.
- Never invents facts. If the note is too vague to act on, such as "make it faster", the task shows one short question. Answering it rewrites the task with the answer.
- Relative days such as "fri" get a calendar date, based on the day the task was written.
- If Claude thinks another group fits better, it suggests a move. It never moves a task itself.
- The original words are always kept and can be viewed. The last rewrite can be undone.
- On failure the task is unchanged and shows the reason with a retry.
- If the task was edited while Claude was working, the user's edit wins.

### Attachments
- A task can have one attachment: a codebase or other folder, a file, or a website. Attach it by dropping it on the task, from the paperclip, or from Recent. Clicking its chip opens it.
- When the user clicks Rewrite, the app skims the attachment and Claude uses it to name the specific thing meant, such as the file or function. The note still decides what the task is.
- **Codebase:** code matching the note's words, branch, uncommitted files, latest commits, project file, README and layout.
- **File:** the start of the text, plus lines matching the note. PDF and Word files work too.
- **Website:** title, summary and start of the page. Pages behind a sign-in can't be read.
- If it can't be read, the rewrite uses only the note and the task says so.

## 4. Today
- Any active task can be added to Today with a button or by dragging it there. It also stays in its group.
- Unfinished tasks from an earlier day appear as "Left over", with Keep and Put back.

## 5. Done
- Checking a task moves it to the Done column, which is always visible.
- Today's finished tasks are open. Earlier days are folded, newest first.
- Search covers all finished tasks. Unchecking restores a task.

## 6. Edit and delete
- Edit title and description. Delete asks for confirmation.

## 7. Settings
- Location of Claude Code (found automatically) and a Test button.

## Not in v1
Plan my day with Claude (next), global shortcut and menu bar capture, Notes import, calendar, reminders, iPhone sync.
