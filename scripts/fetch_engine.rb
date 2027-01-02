# frozen_string_literal: true

# Fetch the pinned etassia-rs engine tree into tmp/engine for native builds.
#
#   ruby scripts/fetch_engine.rb
#
# ETASSIA_ENGINE_DIR may point at an existing local etassia-rs checkout
# instead; the task layer honours it directly, so this script is only for
# fresh CI workspaces and local builds from the pinned commit.
require "fileutils"
require "open3"

ROOT = File.expand_path("..", __dir__)
PIN = File.join(ROOT, "etassia-rs-version.txt")
DEST = File.join(ROOT, "tmp", "engine")

def run!(*command)
  ok = system(*command)
  abort "command failed: #{command.join(' ')}" unless ok
end

commit = File.read(PIN).strip
pin_file = File.join(DEST, "COMMIT")
cached = File.file?(File.join(DEST, "Cargo.toml")) &&
  File.file?(pin_file) &&
  File.read(pin_file).strip == commit
if cached
  puts "engine already at #{commit[0, 12]} in #{DEST}"
  exit 0
end

FileUtils.rm_rf(DEST)
FileUtils.mkdir_p(File.dirname(DEST))
tarball = File.join(ROOT, "tmp", "etassia-rs-#{commit}.tar.gz")
url = "https://codeload.github.com/etassia/etassia-rs/tar.gz/#{commit}"
run!("curl", "--proto", "=https", "--retry", "5", "--connect-timeout", "30",
     "-sSL", "-o", tarball, url)
FileUtils.mkdir_p(DEST)
run!("tar", "xzf", tarball, "--strip-components=1", "-C", DEST)
File.write(pin_file, "#{commit}\n")
puts "fetched etassia-rs #{commit[0, 12]} into #{DEST}"
