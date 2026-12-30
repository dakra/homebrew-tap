class EmacsDmacs < Formula
  desc "GNU Emacs fork with LLM-written patches: GPU rendering, bug fixes, speed-ups"
  homepage "https://github.com/dakra/emacs-dmacs"
  url "https://github.com/dakra/emacs-dmacs/archive/refs/tags/dmacs-32.0.50.20261230.2.tar.gz"
  sha256 "f10a58ae581cf9416638a6478ac0d2d9506d27ece8b65560bf5f011165f68c36"
  license "GPL-3.0-or-later"
  head "https://github.com/dakra/emacs-dmacs.git", branch: "dmacs"

  livecheck do
    url :stable
    regex(/^dmacs[._-]v?(\d+(?:\.\d+)+)$/i)
  end

  option "with-xwidgets", "Build with support for WebKit widgets"

  depends_on "autoconf" => :build
  depends_on "pkgconf" => :build
  depends_on "texinfo" => :build
  depends_on "tree-sitter" => :build
  depends_on "cairo"
  # Emacs compiles Lisp packages to native code while it runs.
  depends_on "gcc"
  depends_on "gdk-pixbuf"
  depends_on "gettext"
  depends_on "giflib"
  depends_on "glib"
  depends_on "gmp"
  depends_on "gnutls"
  depends_on "jpeg-turbo"
  depends_on "libgccjit"
  depends_on "libpng"
  depends_on "librsvg"
  depends_on "libtiff"
  depends_on "little-cms2"
  depends_on :macos
  depends_on "pcre2"
  depends_on "sqlite"
  depends_on "webp"

  conflicts_with "emacs",
                 "d12frosted/emacs-plus/emacs-plus@30",
                 "d12frosted/emacs-plus/emacs-plus@31",
                 "d12frosted/emacs-plus/emacs-plus@32",
                 because: "both install `emacs` and `emacsclient`"

  def install
    # Emacs' INSTALL file advises against -Os, which is Homebrew's default.
    ENV["HOMEBREW_OPTIMIZATION_LEVEL"] = "O2"

    # Allow more than 1024 open files and processes.
    ENV.append_to_cflags "-DFD_SETSIZE=10000 -DDARWIN_UNLIMITED_SELECT"

    # The libraries for native compilation are not in the usual folders.
    ENV.append "LDFLAGS", "-L#{formula_opt_lib("libgccjit")}/gcc/current"
    ENV.prepend_path "LIBRARY_PATH", Dir[formula_opt_lib("gcc")/"gcc/current/gcc/*/[0-9]*"].first

    # Link tree-sitter statically: an update can change its library's name,
    # and Emacs would not start until it is built again.
    ENV["TREE_SITTER_LIBS"] = "#{formula_opt_lib("tree-sitter")}/libtree-sitter.a"

    # Emacs loads this file when it is dumped.  It names the release in bug
    # reports, and finds GCC's libraries when Emacs compiles a package.
    (buildpath/"lisp/site-init.el").write <<~LISP
      ;;; -*- lexical-binding: t; no-byte-compile: t -*-
      (unless emacs-repository-version
        (setq emacs-repository-version "dmacs-#{version}"))
      (with-eval-after-load 'comp
        (dolist (dir (file-expand-wildcards
                      "#{formula_opt_lib("gcc")}/gcc/current/gcc/*/[0-9]*"))
          (add-to-list 'native-comp-driver-options (concat "-L" dir) t)))
    LISP

    args = %W[
      --disable-ns-self-contained
      --disable-silent-rules
      --enable-locallisppath=#{HOMEBREW_PREFIX}/share/emacs/site-lisp
      --infodir=#{info}/#{name}
      --prefix=#{prefix}
      --with-native-compilation=aot
      --with-tree-sitter
      --without-dbus
    ]
    args << "--with-xwidgets" if build.with? "xwidgets"

    system "./autogen.sh"
    system "./configure", *args
    system "make"
    system "make", "install"

    prefix.install "nextstep/Emacs.app"
    app = prefix/"Emacs.app"

    # macOS stops programs in a terminal or shell buffer from using one of these
    # services, or kills them, if Emacs does not describe why.
    {
      "NSBluetoothAlwaysUsageDescription"          => "use Bluetooth",
      "NSCalendarsFullAccessUsageDescription"      => "access your calendars",
      "NSCalendarsUsageDescription"                => "access your calendars",
      "NSCalendarsWriteOnlyAccessUsageDescription" => "add events to your calendars",
      "NSCameraUsageDescription"                   => "use the camera",
      "NSContactsUsageDescription"                 => "access your contacts",
      "NSLocalNetworkUsageDescription"             => "access the local network",
      "NSLocationUsageDescription"                 => "access your location",
      "NSLocationWhenInUseUsageDescription"        => "access your location",
      "NSMicrophoneUsageDescription"               => "use the microphone",
      "NSPhotoLibraryAddUsageDescription"          => "add photos to your library",
      "NSPhotoLibraryUsageDescription"             => "access your photo library",
      "NSRemindersFullAccessUsageDescription"      => "access your reminders",
      "NSRemindersUsageDescription"                => "access your reminders",
    }.each do |key, action|
      system "plutil", "-replace", key, "-string", "A program running in Emacs wants to #{action}.",
             app/"Contents/Info.plist"
    end

    # An app that opens files and org-protocol links in the running Emacs.
    client = prefix/"Emacs Client.app"
    (buildpath/"client.applescript").write <<~APPLESCRIPT
      on open theFiles
        set theArgs to ""
        repeat with theFile in theFiles
          set theArgs to theArgs & " " & quoted form of POSIX path of theFile
        end repeat
        client("-c" & theArgs)
      end open

      on run
        client("-c")
      end run

      on open location theLink
        client("-r " & quoted form of theLink)
      end open location

      on client(theArgs)
        set emacsId to "org.gnu.Emacs"
        do shell script "PATH=#{opt_bin}:#{HOMEBREW_PREFIX}/bin:$PATH emacsclient -n -a '' " & theArgs
        tell application id emacsId to activate
      end client
    APPLESCRIPT
    system "osacompile", "-o", client, "client.applescript"

    resources = client/"Contents/Resources"
    rm resources.glob("{Assets.car,droplet.icns,droplet.rsrc}")
    cp app/"Contents/Resources/Emacs.icns", resources/"applet.icns"

    plist = client/"Contents/Info.plist"
    system "plutil", "-replace", "CFBundleIconFile", "-string", "applet", plist
    system "plutil", "-replace", "CFBundleIconName", "-string", "applet", plist
    system "plutil", "-replace", "CFBundleIdentifier", "-string", "org.gnu.EmacsClient", plist
    system "plutil", "-replace", "CFBundleName", "-string", "Emacs Client", plist
    system "plutil", "-replace", "CFBundleDocumentTypes", "-json",
           '[{"CFBundleTypeRole":"Editor","CFBundleTypeName":"Text Document",' \
           '"LSItemContentTypes":["public.text","public.data"]}]', plist
    system "plutil", "-replace", "CFBundleURLTypes", "-json",
           '[{"CFBundleURLName":"Org Protocol","CFBundleURLSchemes":["org-protocol"]}]', plist

    # The executable has to run from the app to use its Info.plist.
    rm bin/"emacs"
    (bin/"emacs").write <<~SH
      #!/bin/bash
      exec "#{prefix}/Emacs.app/Contents/MacOS/Emacs" "$@"
    SH

    # The program of the service.  macOS shows its file name when it announces
    # the service, and the name of the app in the list of background items.
    # `taskpolicy -a` schedules Emacs like an app.  By default, macOS gives a
    # service and all it starts a low priority and delays its timers.
    service_script = app/"Contents/Resources/Emacs"
    service_script.write <<~SH
      #!/bin/bash
      exec /usr/sbin/taskpolicy -a "#{prefix}/Emacs.app/Contents/MacOS/Emacs" "$@"
    SH
    chmod 0755, service_script
  end

  # The changes that Homebrew and `install` make to the apps break their
  # signatures.
  post_install_steps do
    run "/usr/bin/codesign", args: ["--force", "--deep", "--sign", "-", "{{prefix}}/Emacs.app"]
    run "/usr/bin/codesign", args: ["--force", "--deep", "--sign", "-", "{{prefix}}/Emacs Client.app"]
  end

  def caveats
    <<~EOS
      Emacs.app and Emacs Client.app are in:
        #{opt_prefix}
      To see them in Finder and the Dock, link them to /Applications:
        ln -sf "#{opt_prefix}/Emacs.app" "#{opt_prefix}/Emacs Client.app" /Applications

      Started from one of the apps, Emacs does not know the PATH of your shell.
      Use the service, or the Emacs package exec-path-from-shell.

      Restart Emacs after an upgrade, which removes the old Lisp files.
    EOS
  end

  service do
    run [opt_prefix/"Emacs.app/Contents/Resources/Emacs", "--fg-daemon"]
    # `taskpolicy -a` in the script has no effect without this.
    process_type :interactive
    # The PATH of the shell that installs the formula or starts the service
    environment_variables PATH: PATH.new(ORIGINAL_PATHS, std_service_path_env.split(":")).to_s
    keep_alive crashed: true
    log_path var/"log/emacs-dmacs.log"
    error_log_path var/"log/emacs-dmacs.log"
  end

  test do
    assert_equal "4", shell_output("#{bin}/emacs --batch --eval '(print (+ 2 2))'").strip
    assert_equal "t", shell_output("#{bin}/emacs --batch --eval '(print (fboundp (quote gpu-backend-p)))'").strip
    assert_equal "t", shell_output("#{bin}/emacs --batch --eval '(print (pcre-available-p))'").strip
  end
end
