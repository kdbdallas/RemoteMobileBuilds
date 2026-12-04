#!/usr/bin/env bash
# Run on the remote Mac by XcodeRemoteBuild.sh before an iOS build. Signs in to
# Apple the way match does and saves the session in ~/.fastlane for the build.
#
# Arguments: <repository path under ~/Code> <old|new> <selector> <gdrive email> <interactive: 0|1>
#
# Exit status: 0 signed in, 4 Apple needs a code but nobody can type it,
# 5 an interactive sign-in failed. Anything else means the check could not run.

set -u

# Use the same tools and encoding as XcodeRemoteBuildRemote.sh.
for tool_directory in /opt/homebrew/bin /usr/local/bin "$HOME/.rbenv/shims" "$HOME/.asdf/shims"; do
  [[ -d "$tool_directory" ]] && PATH="$tool_directory:$PATH"
done
export PATH LANG="en_US.UTF-8" LC_ALL="en_US.UTF-8"

cd "$HOME/Code/$1" 2>/dev/null || exit 1

export RMB_LOGIN_PATH="$PATH" RMB_LOGIN_INTERACTIVE="$5"
# Makes Fastlane raise an error instead of waiting for a code.
[[ "$5" == 1 ]] || export SPACESHIP_ONLY_ALLOW_INTERACTIVE_2FA=true FASTLANE_IS_INTERACTIVE=false

export RMB_LOGIN_RUBY='
require "spaceship"
begin
  Spaceship::Portal.login(ENV["FASTLANE_USER"], ENV["FASTLANE_PASSWORD"])
  Spaceship::Portal.client.store_cookie
rescue Interrupt, StandardError => error
  exit 4 if error.message.include?("2FA can only be performed in interactive mode")
  warn "Apple sign-in failed: #{error.message}"
  exit(ENV["RMB_LOGIN_INTERACTIVE"] == "1" ? 5 : 1)
end
'

# The selector is a function in ~/.zshrc. exec keeps the terminal attached to
# the prompt, and restoring PATH keeps ~/.zshrc from changing the Ruby in use.
exec zsh -ic '
"$2" --version "$1" --xcode /Applications/Xcode.app --gdriveemail "$3" >/dev/null || exit 1
export PATH="$RMB_LOGIN_PATH" FASTLANE_USER FASTLANE_PASSWORD
bundle exec ruby -e "$RMB_LOGIN_RUBY"
' zsh "$2" "$3" "$4"
