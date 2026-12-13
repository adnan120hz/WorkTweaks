//
//  Hotd0gShim.h
//  hotd0g
//
//  Created by Simon Münch on 7/24/26.
//

/*
     hotd0g - A sandbox escape for iOS 15.0 - 27.3 (RC).
     Copyright (C) 2026 Simon Münch (lostfnm)

     This program is free software: you can redistribute it and/or modify
     it under the terms of the GNU General Public License as published by
     the Free Software Foundation, either version 3 of the License, or
     (at your option) any later version.

     This program is distributed in the hope that it will be useful,
     but WITHOUT ANY WARRANTY; without even the implied warranty of
     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
     GNU General Public License for more details.

     You should have received a copy of the GNU General Public License
     along with this program.  If not, see <https://www.gnu.org/licenses/>.
*/

#ifndef Hotd0gShim_h
#define Hotd0gShim_h

#import <Foundation/Foundation.h>

void hd_set_logger(void (^log)(NSString *line));

NSDictionary *hd_connect(void);
NSDictionary *hd_grant(NSString *path);         // the bug: resolve a caller bookmark -> scope

NSDictionary *hd_status(NSString *path);
NSDictionary *hd_list(NSString *path);
NSDictionary *hd_read(NSString *path, unsigned long long offset, unsigned long long maxBytes);

NSDictionary *hd_identity(void);

NSDictionary *hd_fid_grant(NSString *path);     // LocalStorage route, fid=<inode>
NSDictionary *hd_photos_grant(NSString *path);  // PhotosFileProvider route, relative traversal
NSArray<NSString *> *hd_container_paths(NSString *prefix); // sweep paths under prefix (canonical /private spelling)

/// Deep sweep: fsgetpath over EVERY inode up to a fresh-file
/// baseline (the pathleak cap), keeping only paths under
/// `prefix`. The shallow sweep above stops at inode 1.2M;
/// on the 2026-12-13 device a fresh file's inode was
/// 32.7M, so container contents (Preferences plists etc.)
/// were never tried. NO time limit (user order 2026-12-13:
/// the 175s budget cut the scan at 193 of ~300 containers;
/// duration depends on how many apps the iPhone has, ~6-7
/// minutes on his). `maxSeconds` <= 0 means unlimited; a
/// positive value is only a caller safety bound. Progress
/// fires about every 2s with fraction/tried/cap/matched/
/// elapsed so the UI never looks hung. `shouldStop`, when
/// given, is called about every 2s with a snapshot of the
/// paths collected so far; returning YES stops the sweep
/// early (target bundle ID already identified — no need to
/// scan the rest). A complete result is cached per prefix
/// for the process; an early-stopped or deadline-cut
/// partial result is returned but NOT cached as complete.
NSArray<NSString *> *hd_deep_container_paths(
    NSString *prefix, double maxSeconds,
    void (^progress)(double fraction, unsigned long long tried,
                     unsigned long long cap, unsigned long long matched,
                     double elapsed),
    BOOL (^shouldStop)(NSArray<NSString *> *pathsSoFar));

#endif /* Hotd0gShim_h */
