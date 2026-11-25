#!/usr/bin/env zsh
defaults write com.apple.Dock persistent-apps -array
killall Dock
true
