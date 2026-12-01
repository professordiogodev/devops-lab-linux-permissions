<p align="center"><img src="assets/banner.svg" alt="Linux Permissions: The Leaky Server" width="100%"></p>

| | |
|-|-|
| **Time** | 90 min |
| **Cost** | free |
| **You need** | Your Ubuntu environment (WSL or OrbStack machine) with sudo |

## How this lab works

1. **Fork** this repository to your own GitHub account (button at the top right).
2. Clone **your fork** in your Ubuntu environment (WSL on Windows, your OrbStack machine on Mac).
3. Read the lab below (the same text is in [`LAB.md`](LAB.md)) and follow the mission. A word in angle brackets in a command, like `<handle>` or `<id>`, is a placeholder: replace it, brackets included, with your own value.
4. Commit the files the lab asks for. There is no questionnaire: your files and your fork are the submission.
5. Commit and push. Open the **Actions** tab of your fork (click *I understand my workflows, go ahead and enable them* the first time). The **Lab check** shows what is still missing.
6. When the check is green, **submit the URL of your fork** in the course platform.

> [!NOTE]
> The check only looks at the files the lab asks you to commit. Your instructor reads your work and may ask you to explain any line.

<p align="center"><img src="assets/divider.svg" alt="" width="100%"></p>

**In short:** some files on a practice server have the wrong owner or permissions. You find every problem first, fix them all in one script, and prove that the fix works.

| You start with | You finish with |
|----------------|-----------------|
| a server where the `intern` user can read the database password, and a deploy that fails with `Permission denied` | a `fix.sh` script that repairs everything, a green `verify.sh`, and an answer to "why not just `chmod -R 777`?" |

## 🎬 The situation

<p align="center"><img src="assets/gifs/situation.gif?v=afe7d83e" width="300" alt="File permissions rw-r----- deny a developer in the group; after chmod g+w the write is allowed"></p>

This lab is a practical job interview. Rui, a staff engineer, hands you a staging server with two problems: a security scan found that the `intern` user can read database passwords, and the last deploy failed with `Permission denied`. His only rule: *"Look first. Do not change anything until you know what is wrong."* The interview has four rounds: investigate, fix, defend your fix, and an optional round about the quick fix everyone suggests.

> [!IMPORTANT]
> **Your mission**
> - Investigate the server like an auditor: find **every** permission problem, without changing anything yet
> - Fix them with least privilege, as a **script** you can run again (`fix.sh`)
> - Prove the fix works with the verifier and by trying to break in as `intern`
> - See, with your own eyes, why `chmod -R 777` is never the answer

**Words in this story:** a *staging server* is a copy of the real (production) server, used to test before customers see anything. *Least privilege* means every user and program gets only the rights it needs, nothing more.

**Time:** 90 min | **Cost:** free | **You need:** your Ubuntu environment (WSL on Windows, or your OrbStack machine on Mac) and `sudo`

> [!NOTE]
> **First time in a terminal?** That is fine: this lab tells you what to type, what you should see, and what it means. Type every command yourself (do not paste whole blocks) and read the output before moving on. Reading output is half of this job.

> This lab creates three users and a folder at `/srv/clippy` on your Ubuntu environment. `sudo ./teardown.sh` removes them whenever you want. Do not run it on a shared or production machine.

<p align="center"><img src="assets/divider.svg" alt="" width="100%"></p>

## Before you start: the 10-minute permission primer

You only need four ideas for the whole lab.

**1. Every file has an owner, a group and a mode.** Run this:

```bash
ls -l /etc/hostname
```

You see something like this (your date and size will differ):

```text
-rw-r--r-- 1 root root 13 Nov 30 08:06 /etc/hostname
```

Read it from left to right:

| Part | Example | Meaning |
|------|---------|---------|
| type | `-` | `-` is a file, `d` is a directory (a folder) |
| owner's rights | `rw-` | the owner may **r**ead and **w**rite, not e**x**ecute |
| group's rights | `r--` | members of the group may only read |
| others' rights | `r--` | everyone else may only read |
| owner | `root` | the user who owns it |
| group | `root` | the group it belongs to |

**2. `r`, `w` and `x` mean different things on files and on directories.** This is the idea people get wrong most often:

| Letter | On a **file** | On a **directory** |
|--------|---------------|--------------------|
| `r` | read the content | list the names inside (`ls`) |
| `w` | change the content | create, rename or delete files inside |
| `x` | run it as a program | **walk through it** (`cd` into it, reach anything below it) |

**3. Modes are often written as three digits.** Each digit is a sum: `r` = 4, `w` = 2, `x` = 1. The first digit is the owner, the second the group, the third everyone else.

| Mode | Owner | Group | Others | Typical use |
|------|-------|-------|--------|-------------|
| `755` | rwx (4+2+1) | r-x (4+1) | r-x | a folder or program everyone may use |
| `750` | rwx | r-x | --- | a folder only the owner and the group may enter |
| `640` | rw- (4+2) | r-- (4) | --- | a secret file the group may read |
| `600` | rw- | --- | --- | a private key |

A fourth digit in front adds a special bit. The only one you need today is **`2` = SGID** on a directory: new files created inside get the directory's group. So `2775` is `775` plus SGID.

**4. `sudo` runs a command as root (the administrator). `sudo -u someone` runs it as another user.** That is how you will *test* a permission for real:

```bash
sudo -u intern cat /srv/clippy/config/app.env    # "try to read it, as the user intern"
```

If you get `Permission denied`, the permission works. If you see the content, it does not.

> [!TIP]
> Lost in a long output? Scroll up, or add `| less` to the command (`q` quits). Typed a wrong command? Press the up arrow to get it back, fix it, press Enter.

<p align="center"><img src="assets/divider.svg" alt="" width="100%"></p>

## Round 1: Investigate (look, do not touch)

<p align="center"><img src="assets/gifs/recon.gif?v=63fae016" width="640" alt="Terminal recording: a secrets file readable by the intern account, and a Permission denied for the deploy user"></p>

**Step 1. Go into the lab folder.** After you cloned your fork, enter its folder (use your own folder name if it differs) and check you are in the right place:

```bash
cd devops-lab-linux-permissions
ls
```

You should see `LAB.md`, `setup.sh`, `fix.sh`, `verify.sh` and a few more files.

**Step 2. Build the exercise server.**

```bash
sudo ./setup.sh
```

It asks for your password (nothing appears while you type it: that is normal) and ends with `Scene ready`. You now have a staging server at `/srv/clippy` with three users:

| User | Who it is | In the group `devs`? |
|------|-----------|----------------------|
| `clippy` | the app itself (a "service account", nobody logs in as it) | no |
| `deploy` | a developer | **yes** |
| `intern` | a new intern | no |

> [!NOTE]
> **Predict** Rui asks for your guesses before you run any command. Write them down, so you can compare them with what you find:
> 1. Can `intern` read `/srv/clippy/config/app.env`?
> 2. Can `deploy` run `/srv/clippy/scripts/deploy.sh`?
> 3. Which files in the tree can **anyone** on the machine modify?

**Step 3. Look at the top of the tree.**

```bash
ls -la /srv/clippy
```

You should see this (dates differ):

```text
drwxr-xr-x 1 intern intern 102 Nov 30 08:06 .
drwxr-xr-x 1 root   root    12 Nov 30 08:06 ..
drwxr-xr-x 1 intern intern  16 Nov 30 08:06 app
drwxr-xr-x 1 intern intern   8 Nov 30 08:06 backups
drwxr-xr-x 1 intern intern  14 Nov 30 08:06 config
drwxr-xr-x 1 root   root     0 Nov 30 08:06 data
-rw-r--r-- 1 intern intern 220 Nov 30 08:06 deploy-error.log
drwxr-xr-x 1 intern intern  20 Nov 30 08:06 keys
drwxrwxrwx 1 root   root    14 Nov 30 08:06 logs
drwxr-xr-x 1 intern intern  18 Nov 30 08:06 scripts
```

Use the primer: who owns almost everything? (The intern. On a real server that alone is a finding.) Which folder ends in `rwx` for **others**?

**Step 4. Look inside each folder.** Same command, one folder at a time:

```bash
ls -la /srv/clippy/config
ls -la /srv/clippy/keys
ls -la /srv/clippy/scripts
```

`config/app.env` shows `-rw-rw-rw-`: owner, group **and everyone else** can read and write the database password.

**Step 5. Try it as the intern, for real.**

```bash
sudo -u intern cat /srv/clippy/config/app.env
```

You see the database password. That is the red line in the security scan.

**Step 6. Let the computer search for you.** Two `find` commands do in a second what would take you minutes:

```bash
find /srv/clippy -perm -o+w      # everything "others" can write to
find /srv/clippy -perm /6000     # files with the setuid or setgid bit
```

The first prints three paths (`main.py`, `app.env` and `logs`). The second prints `/srv/clippy/backups/dump`.

Keep notes as you go: copy the interesting lines into a text file. You need them for your answers.

### Mystery: why did the deploy fail?

Read the error first:

```bash
cat /srv/clippy/deploy-error.log
```

It says `main.py: Permission denied`. Yet `ls -l` shows that file as readable by everyone. Try it as `deploy`, then walk the path with `namei` (it shows the permissions of **every** folder on the way to a file):

```bash
sudo -u deploy cat /srv/clippy/app/releases/v1/main.py
namei -l /srv/clippy/app/releases/v1/main.py
```

`namei` prints one line per step of the path:

```text
f: /srv/clippy/app/releases/v1/main.py
drwxr-xr-x root   root   /
drwxr-xr-x root   root   srv
drwxr-xr-x intern intern clippy
drwxr-xr-x intern intern app
drwx------ intern intern releases
drwxr-xr-x intern intern v1
-rw-rw-rw- intern intern main.py
```

Look for the line that is different from the others. Which directory is the culprit, and what exactly is missing for `deploy`? (Primer, idea 2: what does `x` mean on a **directory**?)

> [!NOTE]
> **Think** Make a table of at least **six** distinct problems. Two rows are filled in to show you the format:
>
> | Path | What is wrong | What could go wrong |
> |------|---------------|---------------------|
> | `config/app.env` | mode 666: everyone can read and write it | anyone on the server steals or changes the database password |
> | `app/releases` | mode 700 owned by intern: nobody else can walk through it | the deploy fails (it did, at 17:52) |
> | ... | ... | ... |

<p align="center"><img src="assets/divider.svg" alt="" width="100%"></p>

## Round 2: Fix it, as a script

You will not type the fix by hand. You write it into **`fix.sh`** (it is already in the repository) so it can be run again on any server, and so a colleague can read exactly what you changed.

**Step 1. Open `fix.sh` in your editor and read it.** The first block (for `config/`) is done for you as an example. Every other block has a goal and a `TODO`. Each block below in this table is one block of the file:

| Block in `fix.sh` | Path | Owner : group | Mode | In plain words |
|-------------------|------|---------------|------|----------------|
| example (done) | `config/` | `root:clippy` | `750` | the app can enter, nobody else |
| example (done) | `config/app.env` | `root:clippy` | `640` | the app reads it, only root writes it, others nothing |
| 1 | `/srv/clippy` | `root:root` | `755` | everyone can enter, only root can change it |
| 1 | `deploy-error.log` | `root:devs` | `640` | developers read it, others nothing |
| 2 | `app/`, `app/releases/`, `app/releases/v1/` | `root:root` | `755` | everyone can walk through, only root changes code |
| 2 | `app/releases/v1/main.py` | `root:clippy` | `640` | the app **reads** it but cannot modify it |
| 3 | `logs/` | `clippy:devs` | `2775` | the app writes, developers read, new files get the group `devs` |
| 3 | every file inside `logs/` | `clippy:devs` | `664` | the existing files (`app.log`, and your test files later) join the group `devs`; nobody outside can write them |
| 4 | `scripts/` and `scripts/deploy.sh` | `root:devs` | `750` | developers can run it, only root can change it |
| 5 | `keys/` | `deploy:deploy` | `700` | only `deploy` can even look inside |
| 5 | `keys/deploy_key` | `deploy:deploy` | `600` | only `deploy` can read the key |
| 6 | `data/` | `clippy:clippy` | `750` | only the app uses it |
| 7 | `backups/` | `root:root` | `750` | only root and its group |
| 7 | `backups/dump` | `root:root` | `755` | a normal program again: **no setuid** (no `4` in front) |

**Step 2. Fill in one block, then test it.** For each block you need one `chown` and one or two `chmod` lines, exactly like the example. Then run your script and the checker:

```bash
sudo ./fix.sh
sudo ./verify.sh
```

Watch the number of `PASS` lines grow after every block. That is how professionals work: one small change, one test.

<details>
<summary>Show a hint for block 2 (several folders at once)</summary>

`chown` and `chmod` accept several paths in one line:

```bash
chown root:root "$B/app" "$B/app/releases" "$B/app/releases/v1"
```

You can also use `chown -R` for a folder and everything inside it, then fix the one file that must be different afterwards.

</details>

<details>
<summary>Show a hint for block 3 (logs/)</summary>

`chgrp devs PATH` changes only the group. `chmod 2775` sets SGID and `rwxrwxr-x` in one go. `"$B"/logs/*` means "every file inside logs/", so one line can fix them all.

</details>

> [!NOTE]
> **Think** (while you work on `logs/`)
> - What does the **SGID bit** on a directory do (`chmod g+s` or the leading `2` in `2775`)?
> - Test it: create a file in `logs/` as `clippy` **before** you set SGID, then **after**, and compare the group with `ls -l`. Use `sudo -u clippy touch /srv/clippy/logs/test1` (and `test2` the second time).

> [!TIP]
> **Stuck?**
>
> | You see | It means | Do this |
> |---------|----------|---------|
> | `sudo: ./fix.sh: command not found` | you are not in the lab folder, or the file is not executable | `cd` into the lab folder; run `chmod +x fix.sh` once |
> | `chown: invalid user: 'clippy:devs '` | a typo or an extra space | compare the line with the example, character by character |
> | `No such file or directory` | a typo in the path | `ls /srv/clippy` and copy the exact name |
> | the script stops halfway | `set -e` stopped it at the first error (that is on purpose) | read the line it printed just before stopping |
> | `stat -c '%U:%G %a' <path>` | not an error: a handy command | prints owner, group and mode of one path in a single line |

<p align="center"><img src="assets/divider.svg" alt="" width="100%"></p>

## Round 3: Defend it, prove it

<p align="center"><img src="assets/gifs/verify.gif?v=9c83c9e2" width="640" alt="Terminal recording: verify.sh ending with ALL CHECKS PASSED 18 of 18"></p>

Two kinds of proof: an automatic one and your own attack.

```bash
sudo ./verify.sh
```

**How to read it.** It runs 18 checks, grouped by topic (`== Secrets ==`, `== Logs ==` and so on). Each line starts with `PASS` or `FAIL` and then says what must be true. For example:

```text
FAIL  keys/deploy_key is deploy:deploy with mode 600
```

means: right now the key does not have owner `deploy`, group `deploy` and mode `600`. Find the block in `fix.sh` for that path, fix it, run `sudo ./fix.sh` and `sudo ./verify.sh` again. Keep going until the last line says **`ALL CHECKS PASSED (18/18)`**.

Now attack your own fix as the intern. Before each line, say out loud what you expect:

```bash
sudo -u intern cat /srv/clippy/config/app.env      # expect: Permission denied
sudo -u intern ls /srv/clippy/data                 # expect: Permission denied
sudo -u clippy cat /srv/clippy/config/app.env      # the app must still work: you see the content
```

Run `sudo ./fix.sh` **a second time** and then `sudo ./verify.sh`. Does anything change or break? A fix script that cannot be run twice is not a fix script.

<p align="center"><img src="assets/divider.svg" alt="" width="100%"></p>

## Round 4 (optional): The quick fix everyone suggests

> [!TIP]
> This round is optional. If your time is up, skip it and go straight to the tear down. If you do it, finish it: it leaves the server broken until you run `fix.sh` again.

The developer on call is tired. They run the "fix" that every forum thread suggests:

```bash
sudo ./panic.sh        # this runs: chmod -R 777 /srv/clippy
sudo ./verify.sh
```

`777` means `rwxrwxrwx`: everyone may do everything, everywhere in the tree.

> [!NOTE]
> **Predict** How many checks do you think will fail? Which ones? Write the number down **before** you run `verify.sh`.

Look at the result. Compare it with your guess. Then ask yourself: the deploy works again, so what exactly got worse?

Restore the safe state with **your** script:

```bash
sudo ./fix.sh
sudo ./verify.sh
```

If a check still fails after `fix.sh`, your script does not cover everything that `chmod -R 777` touched (look at the files inside `logs/`, including the test files you created in Round 2: `find /srv/clippy -perm -o+w` lists what is still world-writable). Improve `fix.sh` until it restores a clean state from *any* starting point.

<p align="center"><img src="assets/divider.svg" alt="" width="100%"></p>

<!-- teardown:start (generated by labs.py, do not edit) -->
## Tear down (mandatory)

<p align="center"><img src="assets/gifs/teardown.gif?v=a8492584" width="640" alt="Terminal recording: teardown.sh then verify-teardown.sh ending with TEARDOWN VERIFIED 5 of 5"></p>

Leftovers keep doors open and pollute the next lab. Removing what you created is part of the job: **prove it is gone**.

Do this **last**, after `verify.sh` is green and your files are pushed (once you tear down, the lab can no longer be verified).

1. Run `sudo ./teardown.sh`. It removes the users `clippy`, `deploy` and `intern`, the group `devs` and `/srv/clippy`.

Then run the proof:

```bash
sudo ./verify-teardown.sh
```

It prints a list of checks and must end with **TEARDOWN VERIFIED**. If it reports leftovers, remove them and run it again.
<!-- teardown:end -->

<!-- submission:start (generated by labs.py, do not edit) -->
## 📬 Submission

Commit and push these files to **your fork**, then submit the **URL of your fork**:

- `fix.sh`: your fix as a script, committed to the repo

Open the **Actions** tab of your fork to see the Lab check. Your instructor reads your files and may ask you to explain any line.
<!-- submission:end -->
