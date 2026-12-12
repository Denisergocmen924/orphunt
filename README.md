# orphunt

**Find the files on your Ubuntu system that no package manager owns.**

orphunt looks at your system and shows you the things that nobody updates:
leftover settings, software you installed by hand, AppImages, and data
that package managers forgot. **It only looks. It never deletes anything.**

```
$ orphunt
orphunt 1.0.0 - find files that no package manager owns

[1/5] Leftover settings of removed packages
  ! 1 removed package(s) still have settings files:
    grub-pc                                       keep it (boot loader)
  → Fix: sudo apt purge <name>   (read the list before you say Y)

[2/5] Software you installed by hand (/usr/local, /opt)
  ✓ Nothing found.

[3/5] AppImages (nobody updates them for you)
  ! Download new versions of these from their web sites:
    /home/me/Applications/Tool.AppImage  (95M, 210 days old - check for a new version)

[4/5] Data left behind by package managers
  ! Nobody tracks these any more:
    /var/lib/flatpak  (2.4G)  flatpak is not installed. No manager owns this. Safe: rm -r

[5/5] Files in /usr that no package owns
  ✓ Nothing found.

Summary
  Leftover packages: 1   Hand installs: 0   AppImages: 1
  Manager leftovers: 1   Untracked files in /usr: 0
  orphunt only looks. It never deletes anything.
  Report: /home/me/orphunt-report.txt
```

---

## Why I made this

I wanted to keep my **whole** Ubuntu system up to date. Not only the apps.
Everything.

So I started to learn how package managers really work. I ran a lot of
commands, made a lot of wrong guesses, and found some big surprises.
Two of them were very real:

- I removed Flatpak with `apt purge`. I was sure it was all gone.
  But **2.4 GB** of Flatpak data was still on my disk.
- A broken Snap backup file of **2 GB** was sitting in a system folder for months.
  Snap itself did not even know about it.

No command told me about these files, because **no package manager owned them**.
So I wrote a small tool that finds them. That tool is orphunt.

---

## What orphunt checks

| # | Check | Why it matters |
|---|---|---|
| 1 | Removed packages that still have settings (`rc`) | `apt remove` keeps settings. Only `apt purge` deletes them. |
| 2 | Software in `/usr/local` and `/opt` | You installed it by hand, so no manager updates it. |
| 3 | AppImages | They have no manager at all. You must update them yourself. |
| 4 | Data left by Flatpak and Snap | A manager only removes what **it** installed. Data it made later can stay. |
| 5 | Files in `/usr` that no package owns | Something put them there. orphunt shows you what. |

orphunt hides normal files that the system makes by itself (caches, and links
that install scripts make), so the list stays short and useful.
Use `orphunt --full` to see everything.

---

## Install

You need Ubuntu (or Debian, Mint, or another system with `dpkg`).

```bash
git clone https://github.com/Denisergocmen924/orphunt.git
cd orphunt
./install.sh
```

The installer checks the signature and the hash of `orphunt` **before** it installs it.
No `sudo` is needed. orphunt goes to `~/.local/bin`.

To remove it: `./install.sh --uninstall`

## Use

```bash
orphunt              # scan and save a report
orphunt --full       # also scan /etc and show cache files
orphunt --update     # check for a new version now
orphunt --rollback   # go back to the version before the last update
```

Some folders can only be read by root. For a full scan:

```bash
sudo ~/.local/bin/orphunt --no-update
```

---

## Safe self-update (the apt idea)

orphunt updates itself, like Snap apps do. It checks once a day.
But I did not want "download a file and run it". So I copied the idea
that keeps apt safe:

| apt | orphunt |
|---|---|
| `Packages` list with a hash for every package | `SHA256SUMS` with the hash of `orphunt` |
| `InRelease`, signed with Ubuntu's key | `SHA256SUMS.asc`, signed with my key |
| `Signed-By:` key saved on your computer | `~/.local/share/orphunt/trusted.gpg`, saved at install time |

**The rules:**

1. Updates come from **one place only**: this GitHub repo, over HTTPS, with no redirects.
2. The list must have a **good signature** from the trusted key. If not: refused.
3. The new file must match the **signed hash**. If not: refused.
4. The new version must be **higher** than yours. Old versions are refused (no downgrade).
5. Your old version is **kept**. `orphunt --rollback` brings it back,
   and automatic updates then skip the version you did not like. (Snap does this too.)
6. orphunt **never** updates itself as root.

The tests try all the bad cases: a changed file, a changed list, a list signed
with another key, an old version, and no internet. All of them are refused.

---

## What I learned

These are the "wow" moments from my learning. orphunt is built on them.

1. **A list is not a package.**
   `apt update` downloads no programs. It only downloads lists: the name,
   version, dependencies and hash of every package. On my system this was
   information about 87,000 packages in 222 MB. That is why
   `apt show` works without internet, but `apt install` does not.

2. **Safety comes from the signature, not from HTTPS.**
   Ubuntu used plain HTTP for years and it was still safe. The `InRelease`
   file is signed. It has the hashes of the lists, and the lists have the
   hashes of the packages. If one byte changes, apt says no.
   HTTPS adds privacy: others cannot see what you download.

3. **The signature and the hash are checked at different times.**
   The signature is checked in `apt update`. The hash of each `.deb`
   is checked in `apt install`.

4. **apt is the manager, dpkg is the worker.**
   apt finds packages, solves dependencies and downloads. dpkg puts the
   files in place and keeps the record of what is installed.
   dpkg cannot undo. After a power cut, it finishes the job: `sudo dpkg --configure -a`.

5. **Who needs whom.**
   When you remove a package, everything that **needs it** is removed too.
   Remove `libc6` and almost everything goes (apt does not let you).
   `autoremove` removes packages that came **automatically** and that
   **nothing needs** any more. Mark important ones with `apt-mark manual`.

6. **A manager only removes what it installed.**
   `apt purge flatpak` removed the Flatpak program. But Flatpak downloaded
   2.4 GB of apps later, and dpkg never knew about them. They stayed.

7. **The `rm` rule.**
   If a manager tracks a file, remove it with the manager. If you use `rm`,
   the manager's records become wrong. But if **nobody** tracks a file
   (like that broken 2 GB Snap backup), `rm` is the right tool.
   orphunt tells you which is which.

8. **Snap keeps old revisions.**
   Snap keeps the last revision so `snap revert` can go back. The `common`
   folder is shared by all revisions. This is where `orphunt --rollback` comes from.

9. **Install scripts make files too.**
   dpkg only lists the files that are inside the `.deb`. But install scripts
   make more files later: links, caches, even NVIDIA kernel modules.
   My first scan showed 71 "unowned" files in `/usr`. After I taught
   orphunt this rule, only the real ones were left.

10. **Read the list before you press Y.**
   The most important habit. Every remove and every upgrade shows a list.
   If you see something you did not expect, say `n` and find out why.

---

## For maintainers: making a release

One time only, make a GPG key and set `REPO` in the `orphunt` file
(`REPO="your-user/orphunt"`):

```bash
gpg --quick-gen-key "Your Name <you@example.com>" ed25519 sign 3y
```

For every release:

1. Make `VERSION` higher in the `orphunt` file.
2. Run `./release.sh`. It writes `SHA256SUMS`, signs it, and checks the result.
3. Commit and push. Installed copies update within a day.

> **Keep your GPG key safe and make a backup.** Installed copies trust only
> this key. If you lose it, users must install orphunt again.

## Tests

```bash
bash tests/run.sh
```

They use a throwaway key and a fake server folder. Run them as a normal user.

## Limits

- orphunt works on systems with `dpkg` only.
- "No package owns this file" does not mean "this file is bad". It means
  "nobody updates it". You decide.
- The first install trusts the key it finds in this repo. Check the
  fingerprint that `install.sh` shows you.

## License

MIT
