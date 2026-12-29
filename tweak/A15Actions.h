#import <Foundation/Foundation.h>
void A15Log(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
void A15LogReset(void);
void A15LogEnvironment(void);
void A15Perform(NSDictionary *button);
void A15PerformPower(NSString *option);              // an id from A15PowerTable
BOOL A15DeviceLocked(void);
NSString *A15SymbolForButton(NSDictionary *button);  // reflects live state
