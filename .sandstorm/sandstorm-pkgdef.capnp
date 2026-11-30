@0xaecd42915acc793f;

using Spk = import "/sandstorm/package.capnp";
# This imports:
#   $SANDSTORM_HOME/latest/usr/include/sandstorm/package.capnp
# Check out that file to see the full, documented package definition format.

const pkgdef :Spk.PackageDefinition = (
  # The package definition. Note that the spk tool looks specifically for the
  # "pkgdef" constant.

  id = "aax9j672p6z8n7nyupzvj2nmumeqd4upa0f7mgu8gprwmy53x04h",
  # Your app ID is actually its public key. The private key was placed in
  # your keyring. All updates must be signed with the same key.

  manifest = (
    # This manifest is included in your app package to tell Sandstorm
    # about your app.

    appTitle = (defaultText = "WordPress"),

    appVersion = 20,  # Increment this for every release.

    appMarketingVersion = (defaultText = "v2026.11.30 (7.1.5)"),
    # Human-readable representation of appVersion. Should match the way you
    # identify versions of your app in documentation and marketing.

    actions = [
      # Define your "new document" handlers here.
      ( title = (defaultText = "New site"),
        nounPhrase = (defaultText = "site"),
        command = .command
        # The command to run when starting for the first time. (".myCommand"
        # is just a constant defined at the bottom of the file.)
      )
    ],

    continueCommand = .command,
    # This is the command called to start your app back up after it has been
    # shut down for inactivity. Here we're using the same command as for
    # starting a new instance, but you could use different commands for each
    # case.

    metadata = (
      icons = (
        appGrid = (svg = embed "app-graphics/wordpress-128.svg"),
        grain = (svg = embed "app-graphics/wordpress-24.svg"),
        market = (svg = embed "app-graphics/wordpress-150.svg"),
        #marketBig = (svg = embed "path/to/market-big-300x300.svg"),
      ),

      website = "https://wordpress.org/",

      codeUrl = "https://github.com/sandstormports/wordpress-sandstorm",

      license = (openSource = gpl2),

      categories = [webPublishing,],

      author = (

        contactEmail = "inbox@jacobweisz.com",

        pgpSignature = embed "pgp-signature",

        upstreamAuthor = "WordPress Project",
      ),

      pgpKeyring = embed "pgp-keyring",

      description = (defaultText = embed "description.md"),
      # The app's description in Github-flavored Markdown format, to be displayed e.g.
      # in an app store. Note that the Markdown is not permitted to contain HTML nor image tags (but
      # you can include a list of screenshots separately).

      shortDescription = (defaultText = "Content management"),
      # A very short (one-to-three words) description of what the app does. For example,
      # "Document editor", or "Notetaking", or "Email client". This will be displayed under the app
      # title in the grid view in the app market.

      changeLog = (defaultText = embed "changeLog.md"),
      # Documents the history of changes in Github-flavored markdown format (with the same restrictions
      # as govern `description`). We recommend formatting this with an H1 heading for each version
      # followed by a bullet list of changes.
    ),
  ),

  sourceMap = (searchPath = [
    (sourcePath = "/opt/app"),
    (sourcePath = "/", hidePaths = ["home", "proc", "sys", "etc/hosts", "etc/passwd"]),
  ]),
  fileList = "/opt/wordpress-sandstorm-build/runtime-files.list",
  alwaysInclude = [
    "sandstorm-manifest", "sandstorm-http-bridge", "sandstorm-http-bridge-config",
    "opt/app/build/wordpress", "opt/app/build/powerbox-http-proxy", "opt/app/build/nginx-file-writes.so",
    "opt/app/.sandstorm/launcher.sh", "opt/app/publishing", "opt/app/runtime",
    "opt/app/wordpress", "opt/app/.sandstorm/utils/get-public-id",
    "etc/hosts", "etc/passwd", "etc/nginx/mime.types", "etc/nginx/fastcgi.conf",
    "etc/ssl/certs/ca-certificates.crt", "usr/share/zoneinfo",
  ],

bridgeConfig = (
  # Used for integrating permissions and roles into the Sandstorm shell
  # and for sandstorm-http-bridge to pass to your app.
  # Uncomment this block and adjust the permissions and roles to make
  # sense for your app.
  # For more information, see high-level documentation at
  # https://docs.sandstorm.io/en/latest/developing/auth/
  # and advanced details in the "BridgeConfig" section of
  # https://github.com/sandstorm-io/sandstorm/blob/master/src/sandstorm/package.capnp
  viewInfo = (
    # For details on the viewInfo field, consult "ViewInfo" in
    # https://github.com/sandstorm-io/sandstorm/blob/master/src/sandstorm/grain.capnp

   permissions = [
   # Permissions which a user may or may not possess.  A user's current
   # permissions are passed to the app as a comma-separated list of `name`
   # fields in the X-Sandstorm-Permissions header with each request.
   #
   # IMPORTANT: only ever append to this list!  Reordering or removing fields
   # will change behavior and permissions for existing grains!  To deprecate a
   # permission, or for more information, see "PermissionDef" in
   # https://github.com/sandstorm-io/sandstorm/blob/master/src/sandstorm/grain.capnp
     (
       name = "admin",
       # Name of the permission, used as an identifier for the permission in cases where string
       # names are preferred.  Used in sandstorm-http-bridge's X-Sandstorm-Permissions HTTP header.

       title = (defaultText = "admin"),
       # Display name of the permission, e.g. to display in a checklist of permissions
       # that may be assigned when sharing.

       description = (defaultText = "allows administrative actions"),
       # Prose describing what this role means, suitable for a tool tip or similar help text.
     ),
     (
       name = "editor",
       # Name of the permission, used as an identifier for the permission in cases where string
       # names are preferred.  Used in sandstorm-http-bridge's X-Sandstorm-Permissions HTTP header.

       title = (defaultText = "editor"),
       # Display name of the permission, e.g. to display in a checklist of permissions
       # that may be assigned when sharing.

       description = (defaultText = "allows publishing of posts of others"),
       # Prose describing what this role means, suitable for a tool tip or similar help text.
     ),
     (
       name = "author",
       # Name of the permission, used as an identifier for the permission in cases where string
       # names are preferred.  Used in sandstorm-http-bridge's X-Sandstorm-Permissions HTTP header.

       title = (defaultText = "author"),
       # Display name of the permission, e.g. to display in a checklist of permissions
       # that may be assigned when sharing.

       description = (defaultText = "allows publishing of own posts"),
       # Prose describing what this role means, suitable for a tool tip or similar help text.
     ),
     (
       name = "contributor",
       # Name of the permission, used as an identifier for the permission in cases where string
       # names are preferred.  Used in sandstorm-http-bridge's X-Sandstorm-Permissions HTTP header.

       title = (defaultText = "contributor"),
       # Display name of the permission, e.g. to display in a checklist of permissions
       # that may be assigned when sharing.

       description = (defaultText = "allows writing of posts"),
       # Prose describing what this role means, suitable for a tool tip or similar help text.
     ),
     (
       name = "subscriber",
       # Name of the permission, used as an identifier for the permission in cases where string
       # names are preferred.  Used in sandstorm-http-bridge's X-Sandstorm-Permissions HTTP header.

       title = (defaultText = "subscriber"),
       # Display name of the permission, e.g. to display in a checklist of permissions
       # that may be assigned when sharing.

       description = (defaultText = "allows profile customization"),
       # Prose describing what this role means, suitable for a tool tip or similar help text.
     ),
   ],
   roles = [
     # Roles are logical collections of permissions.  For instance, your app may have
     # a "viewer" role and an "editor" role
     (
       title = (defaultText = "admin"),
       # Name of the role.  Shown in the Sandstorm UI to indicate which users have which roles.

        permissions  = [true, true, true, true, true],
        # An array indicating which permissions this role carries.
        # It should be the same length as the permissions array in
        # viewInfo, and the order of the lists must match.

        verbPhrase = (defaultText = "can do anything"),
        # Brief explanatory text to show in the sharing UI indicating
        # what a user assigned this role will be able to do with the grain.

        description = (defaultText = "admins can do anything."),
        # Prose describing what this role means, suitable for a tool tip or similar help text.
      ),
      (
        title = (defaultText = "editor"),
        permissions  = [false, true, true, true, true],
        verbPhrase = (defaultText = "can publish posts of others"),
        description = (defaultText = "editors can publish posts of others."),
      ),
      (
        title = (defaultText = "author"),
        permissions  = [false, false, true, true, true],
        verbPhrase = (defaultText = "can publish own posts"),
        description = (defaultText = "authors can publish own posts."),
      ),
      (
        title = (defaultText = "contributor"),
        permissions  = [false, false, false, true, true],
        verbPhrase = (defaultText = "can write posts"),
        description = (defaultText = "contributors can write posts."),
        default = true,
      ),
      (
        title = (defaultText = "subscriber"),
        permissions  = [false, false, false, false, true],
        verbPhrase = (defaultText = "can customize profile"),
        description = (defaultText = "subscribers can customize profile."),
      ),
    ],
  ),
  #apiPath = "/api",
  # Apps can export an API to the world.  The API is to be used primarily by Javascript
  # code and native apps, so it can't serve out regular HTML to browsers.  If a request
  # comes in to your app's API, sandstorm-http-bridge will prefix the request's path with
  # this string, if specified.
),
);

const command :Spk.Manifest.Command = (
  argv = ["/sandstorm-http-bridge", "10000", "--", "/bin/bash", "/opt/app/.sandstorm/launcher.sh"],
  environ = [(key = "PATH", value = "/usr/sbin:/usr/bin:/bin")],
);
