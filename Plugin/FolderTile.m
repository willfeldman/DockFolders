// Dock tile plug-in for a Dock Folders folder.
//
// The Dock loads this (in its helper process) for a folder pinned to the Dock. It does three things:
//   • draws the folder's glass tile (Contents/Resources/tile.png in the folder's app),
//   • redraws it the moment the folder's contents change, with no Dock restart,
//   • adds Edit / Add / New Folder to the tile's right-click menu.
//
// Every folder ships its own copy of this plug-in, and the Dock loads them all into one process.
// Two Objective-C classes with the same name would collide there, so nothing is declared
// statically: each copy builds a class at load time, named by its own Info.plist.

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <dlfcn.h>

static const void *kFolderDirKey = &kFolderDirKey;   // on the class: …/Dock Folders/<id>
static const void *kFolderIDKey = &kFolderIDKey;     // on the class
static const void *kSchemeKey = &kSchemeKey;         // on the class
static const void *kTileKey = &kTileKey;             // on the instance: its NSDockTile
static const void *kMenuKey = &kMenuKey;             // on the instance: its Dock menu

static id DFClassValue(id self, const void *key) {
    return objc_getAssociatedObject(object_getClass(self), key);
}

// The folder's app bundle. Looked up each time, because renaming the folder renames the bundle.
static NSString *DFAppPath(id self) {
    NSString *dir = DFClassValue(self, kFolderDirKey);
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:NULL]) {
        if ([name.pathExtension isEqualToString:@"app"]) return [dir stringByAppendingPathComponent:name];
    }
    return nil;
}

static void DFRefresh(id self, SEL _cmd) {
    NSDockTile *tile = objc_getAssociatedObject(self, kTileKey);
    if (!tile) return;
    NSString *path = [DFAppPath(self) stringByAppendingPathComponent:@"Contents/Resources/tile.png"];
    NSData *data = path ? [NSData dataWithContentsOfFile:path] : nil;
    NSImage *image = data ? [[NSImage alloc] initWithData:data] : nil;
    NSLog(@"Dock Folders: drawing tile for %@ (%@)", DFAppPath(self).lastPathComponent, image ? @"glass" : @"bundle icon");
    if (image) {
        NSSize size = tile.size;
        NSImageView *view = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
        view.imageScaling = NSImageScaleProportionallyUpOrDown;
        view.image = image;
        tile.contentView = view;
    } else {
        tile.contentView = nil;   // fall back to the bundle's own icon
    }
    [tile display];
}

static void DFSetDockTile(id self, SEL _cmd, NSDockTile *tile) {
    NSDistributedNotificationCenter *center = NSDistributedNotificationCenter.defaultCenter;
    [center removeObserver:self];
    objc_setAssociatedObject(self, kTileKey, tile, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!tile) return;
    NSString *name = [@"local.dockfolders.tile." stringByAppendingString:DFClassValue(self, kFolderIDKey)];
    [center addObserver:self selector:@selector(df_refresh) name:name object:nil
     suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
    DFRefresh(self, _cmd);
}

static void DFMenuAction(id self, SEL _cmd, NSMenuItem *item) {
    NSString *scheme = DFClassValue(self, kSchemeKey);
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@://%@", scheme, item.representedObject]];
    BOOL opened = url && [NSWorkspace.sharedWorkspace openURL:url];
    NSLog(@"Dock Folders: menu command %@ %@", item.representedObject, opened ? @"sent" : @"failed");
}

static NSMenu *DFDockMenu(id self, SEL _cmd) {
    // The Dock shows this menu from another process and sends the chosen command back later,
    // by which time a menu nobody holds has been freed. Build it once and keep it.
    NSMenu *menu = objc_getAssociatedObject(self, kMenuKey);
    if (menu) return menu;
    menu = [[NSMenu alloc] init];
    objc_setAssociatedObject(self, kMenuKey, menu, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSArray<NSArray<NSString *> *> *entries = @[
        @[@"Edit Folder", @"edit"],
        @[@"Add Apps…", @"add"],
        @[@"-", @""],
        @[@"New Folder…", @"new"],
    ];
    for (NSArray<NSString *> *entry in entries) {
        if ([entry[0] isEqualToString:@"-"]) {
            [menu addItem:NSMenuItem.separatorItem];
            continue;
        }
        NSMenuItem *item = [menu addItemWithTitle:entry[0] action:@selector(df_menuAction:) keyEquivalent:@""];
        item.target = self;
        item.representedObject = entry[1];
    }
    return menu;
}

__attribute__((constructor)) static void DFLoad(void) {
    @autoreleasepool {
        Dl_info info;
        if (!dladdr((const void *)&DFLoad, &info) || !info.dli_fname) return;
        // …/<id>/<Name>.app/Contents/PlugIns/FolderTile.docktileplugin/Contents/MacOS/FolderTile
        NSString *binary = [NSString stringWithUTF8String:info.dli_fname].stringByResolvingSymlinksInPath;
        NSString *plugin = binary.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
        NSString *app = plugin.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
        NSString *folderDir = app.stringByDeletingLastPathComponent;

        NSDictionary *plist = [NSDictionary dictionaryWithContentsOfFile:[plugin stringByAppendingPathComponent:@"Contents/Info.plist"]];
        NSString *className = plist[@"NSPrincipalClass"];
        NSString *folderID = plist[@"DFFolderID"];
        NSString *scheme = plist[@"DFURLScheme"];
        if (!className.length || !folderID.length || !scheme.length || NSClassFromString(className)) return;

        Class cls = objc_allocateClassPair(NSObject.class, className.UTF8String, 0);
        if (!cls) return;
        class_addMethod(cls, @selector(setDockTile:), (IMP)DFSetDockTile, "v@:@");
        class_addMethod(cls, @selector(dockMenu), (IMP)DFDockMenu, "@@:");
        class_addMethod(cls, @selector(df_refresh), (IMP)DFRefresh, "v@:");
        class_addMethod(cls, @selector(df_menuAction:), (IMP)DFMenuAction, "v@:@");
        class_addProtocol(cls, @protocol(NSDockTilePlugIn));
        objc_registerClassPair(cls);
        objc_setAssociatedObject(cls, kFolderDirKey, folderDir, OBJC_ASSOCIATION_COPY_NONATOMIC);
        objc_setAssociatedObject(cls, kFolderIDKey, folderID, OBJC_ASSOCIATION_COPY_NONATOMIC);
        objc_setAssociatedObject(cls, kSchemeKey, scheme, OBJC_ASSOCIATION_COPY_NONATOMIC);
        NSLog(@"Dock Folders: tile plug-in ready for %@", app.lastPathComponent);
    }
}
