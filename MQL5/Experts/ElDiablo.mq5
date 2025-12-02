//+------------------------------------------------------------------+
//|                                                     ElDiablo.mq5 |
//|                               Converted to MT5 by Assistant AI   |
//+------------------------------------------------------------------+
#property copyright "Assistant AI"
#property link      ""
#property version   "1.00"

//--- INPUTS --------------------------------------------------------
input double   InpRiskPercent = 5;      // Risk Percent
input int      InpSLPoints    = 175;    // SL Points
input int      InpTPPoints    = 600;    // TP Points

input bool     InpUseTrailing = true;   // Use Trailing Stop
input int      InpTriggerBE   = 10;     // Trigger BE (points)
input int      InpTrailDist   = 20;     // Trail Distance (points)
input int      InpTrailStep   = 15;     // Trail Step (points)

input int      InpRSI_Period  = 5;      // RSI Period
input ENUM_TIMEFRAMES InpTrendTF = PERIOD_H1; // Trend Timeframe
input int      InpStartHour   = 8;      // Start Hour
input int      InpEndHour     = 20;     // End Hour

//--- GLOBAL ---------------------------------------------------------
int      magicNumber = 111222;
int      handleMA_H1 = INVALID_HANDLE;
int      handleRSI_M1 = INVALID_HANDLE;
double   maBuffer[];
double   rsiBuffer[];

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
  {
   // Initialize MA on Trend Timeframe (H1)
   handleMA_H1 = iMA(_Symbol, InpTrendTF, 100, 0, MODE_EMA, PRICE_CLOSE);
   if(handleMA_H1 == INVALID_HANDLE)
     {
      Print("Failed to create MA handle");
      return(INIT_FAILED);
     }

   // Initialize RSI on M1
   handleRSI_M1 = iRSI(_Symbol, PERIOD_M1, InpRSI_Period, PRICE_CLOSE);
   if(handleRSI_M1 == INVALID_HANDLE)
     {
      Print("Failed to create RSI handle");
      return(INIT_FAILED);
     }

   ArraySetAsSeries(maBuffer, true);
   ArraySetAsSeries(rsiBuffer, true);

   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   IndicatorRelease(handleMA_H1);
   IndicatorRelease(handleRSI_M1);
  }

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
  {
   //--- TRAILING STOP
   if(InpUseTrailing)
      ManageTrailingStop();

   //--- TIME FILTER
   MqlDateTime dt;
   TimeCurrent(dt);
   if(dt.hour < InpStartHour || dt.hour >= InpEndHour)
      return;

   //--- ONE TRADE AT A TIME
   // Count positions for this symbol and magic number
   if(CountPositions() > 0)
      return;

   //--- NEW BAR FILTER
   if(!IsNewBar())
      return;

   //--- INDICATORS & DATA ------------------------------------------
   // We need MA from H1 at index 1
   if(CopyBuffer(handleMA_H1, 0, 1, 1, maBuffer) < 1) return;
   double MA_H1 = maBuffer[0];

   // We need RSI from M1 at index 1
   if(CopyBuffer(handleRSI_M1, 0, 1, 1, rsiBuffer) < 1) return;
   double RSI_M1 = rsiBuffer[0];

   // We need H1 Close at index 1
   double H1close = iClose(InpTrendTF, 1);

   // We need M1 Close and Open at index 1
   double M1close = iClose(PERIOD_M1, 1);
   double M1open  = iOpen(PERIOD_M1, 1);

   if(H1close == 0 || M1close == 0 || M1open == 0) return;

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double point = _Point;

   //---------------------------------------------------------------
   // BUY SIGNAL
   //---------------------------------------------------------------
   if(H1close > MA_H1 && RSI_M1 < 70)
     {
      if(M1close > M1open)
        {
         double sl = ask - InpSLPoints * point;
         double tp = ask + InpTPPoints * point;
         double lot = GetLotSize(ask, sl);

         if(lot > 0)
           {
            SendOrder(ORDER_TYPE_BUY, lot, ask, sl, tp);
           }
        }
     }

   //---------------------------------------------------------------
   // SELL SIGNAL
   //---------------------------------------------------------------
   if(H1close < MA_H1 && RSI_M1 > 30)
     {
      if(M1close < M1open)
        {
         double sl = bid + InpSLPoints * point;
         double tp = bid - InpTPPoints * point;
         double lot = GetLotSize(bid, sl);

         if(lot > 0)
           {
            SendOrder(ORDER_TYPE_SELL, lot, bid, sl, tp);
           }
        }
     }
  }

//+------------------------------------------------------------------+
//| ManageTrailingStop                                               |
//+------------------------------------------------------------------+
void ManageTrailingStop()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(PositionSelectByTicket(ticket))
        {
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != magicNumber) continue;

         long type = PositionGetInteger(POSITION_TYPE);
         double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
         double sl = PositionGetDouble(POSITION_SL);
         double tp = PositionGetDouble(POSITION_TP);
         double current = (type == POSITION_TYPE_BUY) ? SymbolInfoDouble(_Symbol, SYMBOL_BID) : SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         double point = _Point;

         //--- BUY TRAIL
         if(type == POSITION_TYPE_BUY)
           {
            if(current - openPrice > InpTriggerBE * point)
              {
               double newSL = current - InpTrailDist * point;

               if(sl == 0 || newSL > sl + InpTrailStep * point)
                 {
                  ModifyOrder(ticket, newSL, tp);
                 }
              }
           }

         //--- SELL TRAIL
         if(type == POSITION_TYPE_SELL)
           {
            if(openPrice - current > InpTriggerBE * point)
              {
               double newSL = current + InpTrailDist * point;

               if(sl == 0 || newSL < sl - InpTrailStep * point)
                 {
                  ModifyOrder(ticket, newSL, tp);
                 }
              }
           }
        }
     }
  }

//+------------------------------------------------------------------+
//| GetLotSize                                                       |
//+------------------------------------------------------------------+
double GetLotSize(double entry, double sl)
  {
   double accountBalance = AccountInfoDouble(ACCOUNT_BALANCE);
   double risk = accountBalance * (InpRiskPercent / 100.0);
   double dist = MathAbs(entry - sl);

   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);

   if(dist == 0 || tickSize == 0 || tickValue == 0)
      return 0;

   // Loss amount per lot = (dist / tickSize) * tickValue
   // Lots = Risk / Loss per lot
   double lossPerLot = (dist / tickSize) * tickValue;
   if(lossPerLot == 0) return 0;

   double lot = risk / lossPerLot;

   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double stepLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   if(stepLot > 0)
      lot = MathFloor(lot / stepLot) * stepLot;

   lot = NormalizeDouble(lot, 2);

   if(lot < minLot) lot = minLot;
   if(lot > maxLot) lot = maxLot;

   return lot;
  }

//+------------------------------------------------------------------+
//| IsNewBar                                                         |
//+------------------------------------------------------------------+
bool IsNewBar()
  {
   static datetime last = 0;
   datetime cur[1];
   if(CopyTime(_Symbol, _Period, 0, 1, cur) > 0)
     {
      if(cur[0] != last)
        {
         last = cur[0];
         return true;
        }
     }
   return false;
  }

//+------------------------------------------------------------------+
//| CountPositions                                                   |
//+------------------------------------------------------------------+
int CountPositions()
  {
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(PositionSelectByTicket(ticket))
        {
         if(PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == magicNumber)
            count++;
        }
     }
   return count;
  }

//+------------------------------------------------------------------+
//| Helper: iClose                                                   |
//+------------------------------------------------------------------+
double iClose(ENUM_TIMEFRAMES tf, int shift)
  {
   double buf[1];
   if(CopyClose(_Symbol, tf, shift, 1, buf) > 0)
      return buf[0];
   return 0;
  }

//+------------------------------------------------------------------+
//| Helper: iOpen                                                    |
//+------------------------------------------------------------------+
double iOpen(ENUM_TIMEFRAMES tf, int shift)
  {
   double buf[1];
   if(CopyOpen(_Symbol, tf, shift, 1, buf) > 0)
      return buf[0];
   return 0;
  }

//+------------------------------------------------------------------+
//| Helper: SendOrder                                                |
//+------------------------------------------------------------------+
void SendOrder(ENUM_ORDER_TYPE type, double vol, double price, double sl, double tp)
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
   request.deviation = 10;
   request.magic = magicNumber;
   request.type_filling = GetFillingMode();
   request.comment = "EL DIABLO V6 MT5";

   if(!OrderSend(request, result))
     {
      Print("OrderSend error: ", result.retcode);
     }
   else
     {
      Print("Order Executed. Ticket: ", result.order);
     }
  }

//+------------------------------------------------------------------+
//| Helper: ModifyOrder                                              |
//+------------------------------------------------------------------+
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
   else
     {
      Print("Order Modified. Ticket: ", ticket);
     }
  }

//+------------------------------------------------------------------+
//| Helper: GetFillingMode                                           |
//+------------------------------------------------------------------+
ENUM_ORDER_TYPE_FILLING GetFillingMode()
  {
   long filling = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((filling & SYMBOL_FILLING_FOK) != 0) return ORDER_FILLING_FOK;
   if((filling & SYMBOL_FILLING_IOC) != 0) return ORDER_FILLING_IOC;
   return ORDER_FILLING_RETURN;
  }
