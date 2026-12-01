//  MIT License
//
//  Created on 01/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//

#import <UIKit/UIKit.h>

@class GCActivity;
@class GCField;

NS_ASSUME_NONNULL_BEGIN

/// What the modern detail (`GCModernActivityDetailViewController`) needs from Obj-C code
/// that Swift cannot see directly:
/// - `groupedFields` is declared in `GCActivity+Fields.h`, which imports the generated
///   Swift header and so cannot go in the bridging header.
/// - The legacy screens it still pushes (lap, swim lap, track graph), built with the
///   same setup as `GCActivityDetailViewController`. They go away when those screens are
///   rebuilt (issue #122, second PR).
@interface GCModernDetailBridge : NSObject

/// `[activity groupedFields].groupedPrimaryFields`: groups of related fields, the
/// primary field first.
+(NSArray<NSArray<GCField*>*>*)groupedPrimaryFieldsForActivity:(GCActivity*)activity
    NS_SWIFT_NAME(groupedPrimaryFields(for:));

/// The lap screen, or the swim lap screen for activities using the Garmin swim algorithm.
+(UIViewController*)lapViewControllerForActivity:(GCActivity*)activity lapIndex:(NSUInteger)lapIndex
    NS_SWIFT_NAME(lap(for:lapIndex:));

/// The track graph for a field, or nil when the activity has no track for it. Distance
/// graphs the elevation profile, as in the legacy detail.
+(nullable UIViewController*)trackGraphViewControllerForActivity:(GCActivity*)activity field:(GCField*)field
    NS_SWIFT_NAME(trackGraph(for:field:));

@end

NS_ASSUME_NONNULL_END
