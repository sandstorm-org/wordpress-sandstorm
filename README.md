# WordPress on Sandstorm

Each grain runs upstream WordPress 7.1.5 on Debian 13, PHP 8.4 FPM and nginx. WordPress's SQLite Database Integration 3.1.0 keeps the database local to the grain. This avoids running a database server per site and lets the new driver upgrade a copy of an existing SQLite site. Plugins which require MySQL-specific behavior need individual testing.

The package downloads and verifies versioned releases during the build. A build-time adaptation gives the REST clients headers Sandstorm forwards for nonces and pagination. Nginx translates them for WordPress. Core, the database drop-in and the Sandstorm must-use plugin live in the read-only package. Sandstorm identity and permissions apply on each request. Administrators can install themes and plugins, and grant outbound access through the Powerbox. The dashboard's **Regenerate public site** action generates static files under `/var/www`. Sandstorm serves them independently of the private editor.

The first public snapshot requires **Regenerate public site**. After that, newly published posts and pages, edits to published content, theme switches, and saved theme changes trigger a background rebuild. Draft edits and autosaves stay private. The legacy welcome placeholder does not enable automatic publishing. Each rebuild checks published post and page coverage, including unlinked pages. Missing linked files are reported in the dashboard; a failed page render keeps the last successful snapshot online.

Publishing keeps the grain’s permalink setting. For a site using Plain permalinks, the snapshot uses paths such as `/123/` so each public post has its own file. Feed links use the public address supplied by Sandstorm. The exporter recognizes the site's stored home and site addresses, the publishing session, and editor addresses recorded when posts are saved. For older links containing a former private session address outside that set, replace the link in the editor and rebuild.

## Build

Install spktool and Lima on the host. From the checkout run:

```sh
spktool upgradevm
spktool vm create
spktool build
spktool pack --dev wordpress-dev.spk
spktool verify wordpress-dev.spk
```

Use `spktool vm provision` on an existing project VM after changing PHP or system dependencies. The release URLs and hashes are in `.sandstorm/build.sh`. The build discovers shared libraries in the guest. The release manifest retains the original app ID and the original order of roles and permissions. An in-place Sandstorm upgrade requires a package signed by the owner of that app ID. A development SPK has a separate identity.

## Legacy sites

Export a grain backup before upgrading a production site. On first startup the launcher snapshots `/var/wordpress/wp-content/database/.ht.sqlite` with SQLite's backup API, boots WordPress against that copy, runs the core database upgrade and checks its integrity before promoting it to `/var/wordpress/site.sqlite`. The original database and existing public snapshot stay available. Allow space for a second database and SQLite working files.

The migration keeps post IDs, author accounts and site settings in the database. Uploads, installed themes, plugins and language files keep their existing directories. Migration renders the homepage with the selected theme before promotion. If the legacy theme fails, the grain tries a clean copy of the bundled theme, preserves the old theme files, and records the previous stylesheet and template in the `sandstorm_legacy_theme` option. Legacy regular plugins start inactive because code written for PHP 7 can stop PHP 8 from booting. Their previous activation list is saved in the `sandstorm_legacy_active_plugins` option. Update and reactivate compatible plugins from the dashboard. The old SQLite Integration plugin is superseded by the packaged drop-in.

A failed migration stops startup. Check the grain log and restore a backup if needed. When the database migration version changes, the launcher stages the current database again. Rolling back to an older grain backup also rolls back edits made since that backup.

To smoke-test the files shipped in an SPK, run `sudo tests/grain-smoke.sh wordpress-dev.spk` from `/opt/app` inside the build VM. Pass the extracted legacy grain's `/var` directory as a second argument to exercise migration and compare its posts with the upgraded database. The test works on a temporary copy and exercises the editor, sharing permissions and public snapshot without installing the SPK on a server.
