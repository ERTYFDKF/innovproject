//+----------------------------------------------------------------------+
//|                                                      10hrCross.mq5 |
//|                                                         David J. Lin |
//|                                                                      |
//|Converted to MQL5                                                     |
//+----------------------------------------------------------------------+
#property copyright "David J. Lin"
#property link      ""
#property version   "1.00"

input double Lots=1.0;           // Lots to trade
input int Trigger=20;            // Pips above crossover to trigger
input int Slippage=3;            // Slippage
input int TrailingStop=40;       // Trailing Stop (pips)
input int TakeProfit1=0;         // Take Profit 1 (pips)
input int TakeProfit2=0;         // Take Profit 2 (pips)

input int MA1Period=1;           // MA1 Period
input int MA1Shift=0;            // MA1 Shift
input ENUM_MA_METHOD MA1Method=MODE_EMA;    // MA1 Method
input ENUM_APPLIED_PRICE MA1Price=PRICE_CLOSE;  // MA1 Price

input int MA2Period=10;          // MA2 Period
input int MA2Shift=0;            // MA2 Shift
input ENUM_MA_METHOD MA2Method=MODE_SMA;    // MA2 Method
input ENUM_APPLIED_PRICE MA2Price=PRICE_CLOSE;  // MA2 Price

input int Magic1=1234;           // Magic Number 1
input int Magic2=4321;           // Magic Number 2

int handleMA1 = INVALID_HANDLE;
int handleMA2 = INVALID_HANDLE;
double ma1Buffer[];
double ma2Buffer[];

bool flag_check = true;
datetime lasttime = 0;
datetime crosstime = 0;
double crossprice = 0;
bool flag = false;

//+----------------------------------------------------------------------+
//| Expert initialization function                                   |
//+----------------------------------------------------------------------+
int OnInit()
  {
   handleMA1 = iMA(_Symbol, _Period, MA1Period, MA1Shift, MA1Method, MA1Price);
   handleMA2 = iMA(_Symbol, _Period, MA2Period, MA2Shift, MA2Method, MA2Price);

   if(handleMA1 == INVALID_HANDLE || handleMA2 == INVALID_HANDLE)
      return(INIT_FAILED);

   ArraySetAsSeries(ma1Buffer, true);
   ArraySetAsSeries(ma2Buffer, true);

   return(INIT_SUCCEEDED);
  }

//+----------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+----------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   IndicatorRelease(handleMA1);
   IndicatorRelease(handleMA2);
  }

//+----------------------------------------------------------------------+
//| Expert tick function                                             |
//+----------------------------------------------------------------------+
void OnTick()
  {
   OrderStatus();
   if(flag_check)
      CheckTrigger();
   else
      MonitorOrders();
  }

//+----------------------------------------------------------------------+
//| OrderStatus                                                      |
//+----------------------------------------------------------------------+
void OrderStatus()
  {
   flag_check = true;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(PositionSelectByTicket(ticket))
        {
         if(PositionGetString(POSITION_SYMBOL) == _Symbol)
           {
            long mag = PositionGetInteger(POSITION_MAGIC);
            if(mag == Magic1 || mag == Magic2)
              {
               flag_check = false;
               return;
              }
           }
        }
     }
  }

//+----------------------------------------------------------------------+
//| CheckTrigger                                                     |
//+----------------------------------------------------------------------+
void CheckTrigger()
  {
   datetime timeArr[1];
   if(CopyTime(_Symbol, _Period, 0, 1, timeArr) <= 0) return;

   if(lasttime != timeArr[0])
     {
      // Calculate Indicators
      if(CopyBuffer(handleMA1, 0, 0, 4, ma1Buffer) < 4 || CopyBuffer(handleMA2, 0, 0, 4, ma2Buffer) < 4)
         return;

      // Note: maBuffer is Series.
      // Index 0 is Shift 0. Index 1 is Shift 1.

      double fast1 = ma1Buffer[1];
      double fast2 = ma1Buffer[2];
      double fast3 = ma1Buffer[3];

      double slow1 = ma2Buffer[1];
      double slow2 = ma2Buffer[2];
      double slow3 = ma2Buffer[3];

      // Check for MA cross
      // Cross up 1 bar ago
      if(fast1 > slow1 && fast2 < slow2)
        {
         flag = true;
         crossprice = (fast1 + fast2 + slow1 + slow2) / 4.0;
         crosstime = GetBarTime(1);
        }
      // Cross up 2 bars ago
      else if(fast2 > slow2 && fast3 < slow3)
        {
         flag = true;
         crossprice = (fast2 + fast3 + slow2 + slow3) / 4.0;
         crosstime = GetBarTime(2);
        }

      // Cross down 1 bar ago
      if(fast1 < slow1 && fast2 > slow2)
        {
         flag = false;
         crossprice = (fast1 + fast2 + slow1 + slow2) / 4.0;
         crosstime = GetBarTime(1);
        }
      // Cross down 2 bars ago
      else if(fast2 < slow2 && fast3 > slow3)
        {
         flag = false;
         crossprice = (fast2 + fast3 + slow2 + slow3) / 4.0;
         crosstime = GetBarTime(2);
        }

      lasttime = timeArr[0];
     }

   // Display countdown
   long periodSeconds = PeriodSeconds();
   long secondsLeft = (3 * periodSeconds) - (TimeCurrent() - crosstime);

   if(secondsLeft >= 0)
     {
      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double pt = _Point;

      double triggerprice;
      if(flag) triggerprice = crossprice + (Trigger * pt);
      else     triggerprice = crossprice - (Trigger * pt);

      double triggerpips = ((ask + bid)/2.0 - crossprice) / pt;
      Comment("Minutes in window of opportunity = ", secondsLeft/60, ". Cross-Price = ", crossprice, ". Pips from Trigger = ", triggerpips, ".");

      // Enter Long
      if(ask >= triggerprice && flag == true)
        {
         double sl = GetLow(1);
         SendOrder(ORDER_TYPE_BUY, Lots, ask, sl, TakeLong(ask, TakeProfit1), Magic1);
         SendOrder(ORDER_TYPE_BUY, Lots, ask, sl, TakeLong(ask, TakeProfit2), Magic2);
        }

      // Enter Short
      if(bid <= triggerprice && flag == false)
        {
         double sl = GetHigh(1);
         SendOrder(ORDER_TYPE_SELL, Lots, bid, sl, TakeShort(bid, TakeProfit1), Magic1);
         SendOrder(ORDER_TYPE_SELL, Lots, bid, sl, TakeShort(bid, TakeProfit2), Magic2);
        }
     }
   else
     {
      Comment("No Cross-over in the past 3 hours ... still anticipating ...");
     }
  }

//+----------------------------------------------------------------------+
//| MonitorOrders                                                    |
//+----------------------------------------------------------------------+
void MonitorOrders()
  {
   TrailingAlls(TrailingStop);
  }

//+----------------------------------------------------------------------+
//| TrailingAlls                                                     |
//+----------------------------------------------------------------------+
void TrailingAlls(int trail)
  {
   if(trail == 0) return;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(PositionSelectByTicket(ticket))
        {
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         long mag = PositionGetInteger(POSITION_MAGIC);
         if(mag != Magic1 && mag != Magic2) continue;

         double stopcrnt = PositionGetDouble(POSITION_SL);
         long type = PositionGetInteger(POSITION_TYPE);
         double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
         double tp = PositionGetDouble(POSITION_TP);
         double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         double pt = _Point;

         double stopcal;
         bool modify = false;

         if(type == POSITION_TYPE_BUY)
           {
            stopcal = bid - (trail * pt);
            if(stopcrnt == 0 || stopcal > stopcrnt)
              {
               ModifyOrder(ticket, stopcal, tp);
              }
           }
         else if(type == POSITION_TYPE_SELL)
           {
            stopcal = ask + (trail * pt);
            if(stopcrnt == 0 || stopcal < stopcrnt)
              {
               ModifyOrder(ticket, stopcal, tp);
              }
           }

         long orderTime = (long)PositionGetInteger(POSITION_TIME);
         long countdown = TimeCurrent() - orderTime;
         Comment("Minutes since order submission = ", countdown/60, ".");
        }
     }
  }

//+----------------------------------------------------------------------+
//| Helper Functions                                                 |
//+----------------------------------------------------------------------+
double TakeLong(double price, int take)
  {
   if(take == 0) return 0.0;
   return price + (take * _Point);
  }

double TakeShort(double price, int take)
  {
   if(take == 0) return 0.0;
   return price - (take * _Point);
  }

datetime GetBarTime(int shift)
  {
   datetime t[1];
   if(CopyTime(_Symbol, _Period, shift, 1, t) > 0) return t[0];
   return 0;
  }

double GetLow(int shift)
  {
   double l[1];
   if(CopyLow(_Symbol, _Period, shift, 1, l) > 0) return l[0];
   return 0.0;
  }

double GetHigh(int shift)
  {
   double h[1];
   if(CopyHigh(_Symbol, _Period, shift, 1, h) > 0) return h[0];
   return 0.0;
  }

void SendOrder(ENUM_ORDER_TYPE type, double vol, double price, double sl, double tp, int magic)
  {
   MqlTradeRequest request;
   MqlTradeResult result;
   ZeroMemory(request);
   ZeroMemory(result);

   request.action = TRADE_ACTION_DEAL;
   request.symbol = _Symbol;
   request.volume = vol;
   request.type = type;
   request.price = price;
   request.sl = sl;
   request.tp = tp;
   request.deviation = Slippage;
   request.magic = magic;
   request.type_filling = GetFillingMode();
   request.comment = "10hrCross";

   if(!OrderSend(request, result))
     {
      Print("OrderSend error: ", result.retcode);
     }
  }

void ModifyOrder(ulong ticket, double sl, double tp)
  {
   MqlTradeRequest request;
   MqlTradeResult result;
   ZeroMemory(request);
   ZeroMemory(result);

   request.action = TRADE_ACTION_SLTP;
   request.position = ticket;
   request.symbol = _Symbol;
   request.sl = sl;
   request.tp = tp;

   if(!OrderSend(request, result))
     {
      Print("OrderModify error: ", result.retcode);
     }
  }

ENUM_ORDER_TYPE_FILLING GetFillingMode()
  {
   long filling = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((filling & SYMBOL_FILLING_FOK) != 0) return ORDER_FILLING_FOK;
   if((filling & SYMBOL_FILLING_IOC) != 0) return ORDER_FILLING_IOC;
   return ORDER_FILLING_RETURN;
  }
