# kweb Usage

`kweb` builds Krypton web projects, previews the generated site, and deploys
the contents of `dist/` by FTP. You can use the macOS app or the command line.

## Install Location

The packaged macOS tools are normally installed here:

```text
/Applications/Krypton/kweb.app
/Applications/Krypton/kweb.app/Contents/MacOS/kweb-cli
```

Open the GUI with:

```bash
open /Applications/Krypton/kweb.app
```

Run the packaged CLI directly with:

```bash
/Applications/Krypton/kweb.app/Contents/MacOS/kweb-cli
```

If `kweb` is already on your `PATH`, use `kweb` in the examples below.

## Project Layout

A static kweb project normally contains:

```text
my-site/
  site.htk
  export.htk
  dist/
    index.html
```

- `site.htk` contains page functions, layout, navigation, and styles.
- `export.htk` generates the final files.
- `dist/` is generated output. This is the only folder deployed by kweb.

`.htk` files are Krypton source files for web work. They commonly import
`k:htmk`, build HTML strings with helpers such as `htPage`, `htH1`, `htP`, and
`htA`, then write finished pages into `dist/`.

## Create A Site

```bash
kweb init my-site
cd my-site
```

Edit `site.htk` and `export.htk`, then build the project.

## Build

Run this from the project folder containing `export.htk`:

```bash
kweb build
```

The build compiles and runs `export.htk`. Generated pages are written to
`dist/`.

Check the output:

```bash
find dist -type f
```

If kweb says `No files found in dist/`, build first and confirm that
`export.htk` calls `writeFile()` for the pages you expect.

## Preview Locally

```bash
kweb serve 8080
```

Then open:

```text
http://localhost:8080
```

The port is optional; the default is `8080`:

```bash
kweb serve
```

The preview server serves `dist/`. Stop it with `Control-C`. It is a
development server and should not be exposed as a production server.

## Use The macOS GUI

1. Open `kweb.app`.
2. Set **Project** to the folder containing `export.htk` and `dist/`.
3. Leave the **kweb** field on the bundled `kweb-cli` unless testing another
   build.
4. Select **Build**.
5. Review the terminal output at the bottom.
6. Select **Open dist** to inspect the generated files.
7. Enter the FTP host, username, password, and optional remote directory.
8. Select **Deploy**.

The GUI password field is secure. The password is passed to the deploy process
for that run; do not put passwords in project files or commit them to Git.

## FTP Deployment

Build before deploying:

```bash
kweb build
```

Deploy `dist/` to the FTP login root:

```bash
kweb deploy 88.223.85.17 username
```

For Hostinger accounts that already begin inside `public_html`, leave the
remote directory blank. Do not enter `public_html` or the site will be placed
one level too deep.

Deploy into a folder under the FTP login root:

```bash
kweb deploy 88.223.85.17 username test-folder
```

This sends `dist/index.html` to `test-folder/index.html`.

Blank, `.`, and `./` all mean the FTP login root. Remote paths containing
parent traversal such as `../` are rejected.

> **Hidden/unlisted rule:** do not deploy or link hidden/unlisted material
> (for example KASH — Krypton Atomic Shell, sealed kapsule at
> `/kapsules/kash`, shebang `#!/kapsules/kash`; kst runner
> `#!/kapsules/kst`) until Brian approves release.

### Password Options

Let kweb request or obtain the password through the GUI, or set it for one CLI
command:

```bash
KWEB_FTP_PASSWORD='your-password' kweb deploy 88.223.85.17 username .
```

The final positional argument also accepts a password, but it can appear in
shell history and process listings:

```bash
kweb deploy 88.223.85.17 username test-folder your-password
```

Prefer the GUI secure field or `KWEB_FTP_PASSWORD`.

## Daily Workflow

```bash
cd /path/to/my-site
kweb build
kweb serve 8080
```

After checking the site locally, stop the server and deploy:

```bash
KWEB_FTP_PASSWORD='your-password' kweb deploy 88.223.85.17 username .
```

With the GUI, the same workflow is:

```text
Choose Project -> Build -> Open dist -> Deploy
```

## Updating A Page

1. Edit the page function in `site.htk` or `export.htk`.
2. Make sure the exporter writes the page into `dist/`.
3. Run `kweb build`.
4. Preview with `kweb serve`.
5. Deploy when the generated page is correct.

Example exporter:

```krypton
import "k:htmk"

func homePage() {
    emit htPage("My Site", htMetaViewport(),
        htH1("Hello") + htP("Built with Krypton"))
}

just run {
    writeFile("dist/index.html", homePage())
}
```

## Troubleshooting

### `No files found in dist/`

Run `kweb build` from the project folder. Confirm `dist/` exists and contains
files.

### `Access denied: 530`

The FTP host, username, or password is wrong. Hostinger FTP usernames may look
like a domain name but must match the exact FTP account username.

### Files appear in `public_html/public_html/`

Remove `public_html` from **Remote dir**. The FTP account already starts there.

### Files went into the wrong subfolder

The remote directory is relative to the FTP login root. Leave it blank for the
root or enter only the intended child folder, such as `kweb-test`.

### Build runs from `/` or cannot find `export.htk`

Set **Project** to the actual project directory, not the kweb application or
the filesystem root.

### Port already in use

Choose another preview port:

```bash
kweb serve 8081
```

### Deployment stops during an upload

kweb stops on the first failed file and exits unsuccessfully. Check the final
FTP error, correct the connection or remote path, and run Deploy again.

## Command Reference

```text
kweb init <name>
kweb build
kweb serve [port]
kweb deploy <host> <user> [remote-dir] [password]
```

Run `kweb` without arguments to print the built-in help.
