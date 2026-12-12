set -eu
dest="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/Probe"
mkdir -p "$dest"
cd "$SRCROOT/../RouteLab"
rsync -a --delete --exclude xcuserdata --exclude .DS_Store --exclude '*.xcuserstate' \
    RouteLab RouteLab.xcodeproj "$dest/"
