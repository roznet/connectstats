//  MIT Licence
//
//  Created on 26/09/2012.
//
//  Copyright (c) 2012 Brice Rosenzweig.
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

#import "GCCellMap.h"
#import "GCViewConfig.h"

@implementation GCCellMap

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier
{
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        // Initialization code
        self.mapController = [[[GCMapViewController alloc] initWithNibName:nil bundle:nil] autorelease];
        self.mapController.disableInfoViews = true;
        [self.contentView addSubview:(self.mapController).view];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        if ([GCViewConfig isVoltCobaltStyle]) {
            self.backgroundColor = [UIColor clearColor];
            self.contentView.backgroundColor = [UIColor clearColor];
            UIView * mapView = self.mapController.view;
            mapView.layer.cornerRadius = 18.0;
            mapView.layer.cornerCurve = kCACornerCurveContinuous;
            mapView.layer.borderWidth = 1.0;
            mapView.layer.borderColor = [UIColor colorWithRed:0x25/255.0 green:0x2A/255.0 blue:0x38/255.0 alpha:1.0].CGColor;
            mapView.clipsToBounds = YES;
        }
    }
    return self;
}

-(void)dealloc{
    [_mapController release];
    [super dealloc];
}

- (void)layoutSubviews {
	[super layoutSubviews];
    CGRect rect = self.contentView.bounds;
    if ([GCViewConfig isVoltCobaltStyle]) {
        rect = CGRectInset(rect, 14.0, 6.0);
    }

    [self.mapController setupFrames:rect];
    [self.mapController zoomInOnRoute];
}

- (void)setSelected:(BOOL)selected animated:(BOOL)animated
{
    [super setSelected:selected animated:animated];

    // Configure the view for the selected state
}

@end
