//+------------------------------------------------------------------+
//|                                       Martingale_Strategy_EA.mq5 |
//|                                  Copyright 2023, Custom Engineer |
//|                                          https://www.example.com |
//+------------------------------------------------------------------+
#property copyright "Copyright 2023, Custom Engineer"
#property link      "https://www.example.com"
#property version   "1.00"

// #include <Trade\Trade.mqh> // Removed to prevent conflicts and preprocessor errors.
// Standalone OrderSend functions are implemented below.

input group "Money Management"
input double InpInitialLot = 0.01;       // Initial Lot Size
input double InpLotMultiplier = 2.0;     // Martingale Multiplier (Aggressive/Standard)
input int    InpMaxTrades = 10;          // Max Grid Levels
input double InpMaxRiskPercent = 50.0;   // Max Risk % (Equity Protection)

input group "Stop Loss Settings"
input double InpStopLossPips = 0.0;      // Hard Stop Loss (Pips, 0=Disable)
input double InpTrailingStopPips = 0.0;  // Trailing Stop (Pips, 0=Disable)

input group "Grid Settings"
input int    InpGridDistance = 100;      // Distance between orders (Pips) (Optimized for Gold)
input double InpGridExpansion = 1.3;     // Grid Distance Multiplier (Expands grid for survival)
input double InpTakeProfitPips = 50.0;   // Centralized Take Profit (Pips) (Bigger win targets)
input bool   InpUseATR_TP = false;       // Use ATR for TP
input int    InpATR_Period = 14;         // ATR Period
input double InpATR_Multiplier = 2.0;    // ATR Multiplier for TP

input group "Entry Filters"
input bool   InpUseADX = true;           // Use ADX Filter
input int    InpADXPeriod = 14;          // ADX Period
input double InpADXThreshold = 25.0;     // Min ADX Value (Trend Strength)

input group "Profit Targets"
input double InpGlobalProfitUSD = 0.0;   // Global Profit Target USD (0=Disable)
input double InpGlobalProfitPips = 0.0;  // Global Profit Target Pips (0=Disable)

input group "Time Filter"
input string InpStartTime = "00:00";     // Start Time (HH:MM)
input string InpEndTime   = "23:59";     // End Time (HH:MM)

input group "System"
input int    InpMagicNumber = 999002;    // Magic Number
input int    InpSlippage = 3;            // Slippage (Points)

// Global Variables
int    glHandleATR;
int    glHandleRSI;
int    glHandleEMA;
int    glHandleADX;
double glATRBuffer[];
double glRSIBuffer[];
double glEMABuffer[];
double glADXBuffer[];
datetime glLastBarTime = 0;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
  {
   // Initialize Indicators
   if(InpUseATR_TP)
     {
      glHandleATR = iATR(_Symbol, _Period, InpATR_Period);
      if(glHandleATR == INVALID_HANDLE) { Print("Error creating ATR handle"); return(INIT_FAILED); }
     }

   // Strategy Indicators (RSI + EMA for Trend/Entry)
   glHandleRSI = iRSI(_Symbol, _Period, 14, PRICE_CLOSE);
   glHandleEMA = iMA(_Symbol, _Period, 50, 0, MODE_EMA, PRICE_CLOSE);

   if(InpUseADX)
     {
      glHandleADX = iADX(_Symbol, _Period, InpADXPeriod);
      if(glHandleADX == INVALID_HANDLE) { Print("Error creating ADX handle"); return(INIT_FAILED); }
     }

   if(glHandleRSI == INVALID_HANDLE || glHandleEMA == INVALID_HANDLE)
     {
      Print("Error creating Strategy Indicator handles");
      return(INIT_FAILED);
     }

   ArraySetAsSeries(glATRBuffer, true);
   ArraySetAsSeries(glRSIBuffer, true);
   ArraySetAsSeries(glEMABuffer, true);
   if(InpUseADX) ArraySetAsSeries(glADXBuffer, true);

   Print("Martingale Strategy EA Initialized.");
   return(INIT_SUCCEEDED);
  }
//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   IndicatorRelease(glHandleATR);
   IndicatorRelease(glHandleRSI);
   IndicatorRelease(glHandleEMA);
   if(InpUseADX) IndicatorRelease(glHandleADX);
   Comment("");
  }
//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
  {
   // Check Time Filter
   datetime now = TimeCurrent();
   MqlDateTime dt;
   TimeToStruct(now, dt);

   string currentTimeStr = StringFormat("%02d:%02d", dt.hour, dt.min);
   bool isTimeAllowed = (currentTimeStr >= InpStartTime && currentTimeStr <= InpEndTime);

   // Data structures
   int totalBuy = 0;
   int totalSell = 0;
   double profitBuy = 0.0;
   double profitSell = 0.0;
   double lastBuyPrice = 0.0;
   double lastSellPrice = 0.0;
   double lastBuyLot = 0.0;
   double lastSellLot = 0.0;

   // Count Positions
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket <= 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      double prof = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);

      if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY)
        {
         totalBuy++;
         profitBuy += prof;
         // Find the last opened buy (usually the one with lowest open price in a grid drop, or just last opened time)
         double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
         if(lastBuyPrice == 0 || openPrice < lastBuyPrice)
           {
            lastBuyPrice = openPrice;
            lastBuyLot = PositionGetDouble(POSITION_VOLUME);
           }
        }
      else if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_SELL)
        {
         totalSell++;
         profitSell += prof;
         double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
         if(lastSellPrice == 0 || openPrice > lastSellPrice)
           {
            lastSellPrice = openPrice;
            lastSellLot = PositionGetDouble(POSITION_VOLUME);
           }
        }
     }

   // Dashboard
   string comment = "Martingale Strategy EA\n";
   comment += "----------------------\n";
   comment += StringFormat("Time: %s (Allowed: %s)\n", currentTimeStr, isTimeAllowed ? "Yes" : "No");
   comment += StringFormat("Buys: %d | Profit: %.2f\n", totalBuy, profitBuy);
   comment += StringFormat("Sells: %d | Profit: %.2f\n", totalSell, profitSell);
   comment += StringFormat("Total Profit: %.2f\n", profitBuy + profitSell);
   Comment(comment);

   // Risk Management: Max Risk Percent (Equity Stop Out)
   if(InpMaxRiskPercent > 0)
     {
      double equity = AccountInfoDouble(ACCOUNT_EQUITY);
      double balance = AccountInfoDouble(ACCOUNT_BALANCE);
      // If Drawdown > MaxRiskPercent
      // Drawdown = Balance - Equity
      // Percentage = (Drawdown / Balance) * 100
      double drawdownPct = 0;
      if(balance > 0) drawdownPct = ((balance - equity) / balance) * 100.0;

      if(drawdownPct >= InpMaxRiskPercent)
        {
         CloseAll();
         Print("Max Risk Percent Reached. Closing All.");
         return;
        }
     }

   // Global Profit Closure
   bool closeProfit = false;
   double totalProfit = profitBuy + profitSell;

   if(InpGlobalProfitUSD > 0 && totalProfit >= InpGlobalProfitUSD) closeProfit = true;

   // Global Profit Pips
   if(InpGlobalProfitPips > 0)
     {
      double totalPips = 0;
      double pipVal = GetPipValue(); // 1 or 10 points
      double pointVal = SymbolInfoDouble(_Symbol, SYMBOL_POINT);

      for(int i=PositionsTotal()-1; i>=0; i--)
        {
         ulong ticket = PositionGetTicket(i);
         if(ticket <= 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

         double entry = PositionGetDouble(POSITION_PRICE_OPEN);
         double current = PositionGetDouble(POSITION_PRICE_CURRENT);
         double diff = 0;

         if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY)
            diff = (current - entry);
         else
            diff = (entry - current);

         if(pointVal > 0 && pipVal > 0)
            totalPips += (diff / pointVal) / pipVal;
        }

      if(totalPips >= InpGlobalProfitPips) closeProfit = true;
     }

   if(closeProfit)
     {
      CloseAll();
      return;
     }

   // Centralized TP Update (Trailling / Breakeven)
   // We should ensure all positions have the correct TP.
   // This is usually done after a new trade or periodically.
   // Also check for Close on Profit (if price reached target but TP order not triggered)
   if(totalBuy > 0) CheckCloseOnProfit(POSITION_TYPE_BUY, totalBuy);
   if(totalSell > 0) CheckCloseOnProfit(POSITION_TYPE_SELL, totalSell);

   if(totalBuy > 0) UpdateTakeProfit(POSITION_TYPE_BUY, totalBuy);
   if(totalSell > 0) UpdateTakeProfit(POSITION_TYPE_SELL, totalSell);

   // Entry & Grid Logic
   // Check New Bar for Entry to avoid spam?
   // Grid logic usually runs on Tick to catch price moves, but Entry on New Bar is safer.
   // We'll run Entry on New Bar, Grid on Tick.

   bool isNewBar = IsNewBar();

   // 1. Initial Entry
   if(totalBuy == 0 && totalSell == 0 && isTimeAllowed && isNewBar)
     {
      // Technical Analysis Entry (RSI + EMA)
      int trend = GetTrendDirection();
      if(trend == 1) // Buy Signal
        {
         OpenTrade(ORDER_TYPE_BUY, InpInitialLot);
        }
      else if(trend == -1) // Sell Signal
        {
         OpenTrade(ORDER_TYPE_SELL, InpInitialLot);
        }
     }

   // 2. Grid Management (Martingale)
   // Check margin availability first

   // Buy Grid
   if(totalBuy > 0 && totalBuy < InpMaxTrades)
     {
      double currentAsk = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      // If price dropped GridDistance below last buy
      double distance = (lastBuyPrice - currentAsk) / _Point;

      double pipVal = GetPipValue();
      double dynamicDistance = InpGridDistance * MathPow(InpGridExpansion, totalBuy - 1);

      if(distance >= dynamicDistance * pipVal)
        {
         double newLot = lastBuyLot * InpLotMultiplier;
         newLot = NormalizeLot(newLot);
         OpenTrade(ORDER_TYPE_BUY, newLot);
        }
     }

   // Sell Grid
   if(totalSell > 0 && totalSell < InpMaxTrades)
     {
      double currentBid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      // If price rose GridDistance above last sell
      double distance = (currentBid - lastSellPrice) / _Point;
      double pipVal = GetPipValue();
      double dynamicDistance = InpGridDistance * MathPow(InpGridExpansion, totalSell - 1);

      if(distance >= dynamicDistance * pipVal)
        {
         double newLot = lastSellLot * InpLotMultiplier;
         newLot = NormalizeLot(newLot);
         OpenTrade(ORDER_TYPE_SELL, newLot);
        }
     }
  }

//+------------------------------------------------------------------+
//| Helper: Get Close Price                                          |
//+------------------------------------------------------------------+
double GetClose(int index)
  {
   double buffer[];
   ArraySetAsSeries(buffer, true);
   if(CopyClose(_Symbol, _Period, index, 1, buffer) > 0)
      return buffer[0];
   return 0.0;
  }

//+------------------------------------------------------------------+
//| Helper: Get Time                                                 |
//+------------------------------------------------------------------+
datetime GetTime(int index)
  {
   datetime buffer[];
   ArraySetAsSeries(buffer, true);
   if(CopyTime(_Symbol, _Period, index, 1, buffer) > 0)
      return buffer[0];
   return 0;
  }

//+------------------------------------------------------------------+
//| Helper: Get Trend Direction (-1 Sell, 0 None, 1 Buy)             |
//+------------------------------------------------------------------+
int GetTrendDirection()
  {
   // Check ADX Trend Strength
   if(InpUseADX)
     {
      if(CopyBuffer(glHandleADX, 0, 1, 1, glADXBuffer) <= 0) return 0;
      if(glADXBuffer[0] < InpADXThreshold) return 0; // Trend is too weak/ranging
     }

   // Copy Buffers
   if(CopyBuffer(glHandleRSI, 0, 1, 1, glRSIBuffer) <= 0) return 0;
   if(CopyBuffer(glHandleEMA, 0, 1, 1, glEMABuffer) <= 0) return 0;

   double rsi = glRSIBuffer[0];
   double ema = glEMABuffer[0];
   double price = GetClose(1); // Close of previous bar

   // Logic:
   // Buy: Price > EMA (Uptrend) && RSI < 45 (Pullback/Dip)
   // Sell: Price < EMA (Downtrend) && RSI > 55 (Pullback/Rally)

   if(price > ema && rsi < 50) return 1;
   if(price < ema && rsi > 50) return -1;

   return 0;
  }

//+------------------------------------------------------------------+
//| Helper: Open Trade                                               |
//+------------------------------------------------------------------+
void OpenTrade(ENUM_ORDER_TYPE type, double vol)
  {
   // Check Margin and Adjust Lot
   double marginRequired = 0.0;
   double priceForMargin = SymbolInfoDouble(_Symbol, type==ORDER_TYPE_BUY?SYMBOL_ASK:SYMBOL_BID);

   if(!OrderCalcMargin(type, _Symbol, vol, priceForMargin, marginRequired))
     {
      Print("Error calculating margin.");
      return;
     }

   double freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(freeMargin < marginRequired)
     {
      // Try to adjust lot size to fit available margin
      double maxLot = AdjustLotForMargin(freeMargin, priceForMargin, type);
      if(maxLot > 0)
        {
         // Log warning only once per minute to avoid spam
         static datetime lastLog = 0;
         if(TimeCurrent() - lastLog > 60)
           {
            PrintFormat("Warning: Insufficient margin for %.2f lots. Adjusting to %.2f lots.", vol, maxLot);
            lastLog = TimeCurrent();
           }
         vol = maxLot;
        }
      else
        {
         // Log failure only once per minute
         static datetime lastFailLog = 0;
         if(TimeCurrent() - lastFailLog > 60)
           {
            Print("Not enough money for trade (even min lot).");
            lastFailLog = TimeCurrent();
           }
         return;
        }
     }

   // Prepare Request
   MqlTradeRequest request;
   MqlTradeResult result;
   ZeroMemory(request);
   ZeroMemory(result);

   request.action = TRADE_ACTION_DEAL;
   request.symbol = _Symbol;
   request.volume = vol;
   request.type = type;
   request.magic = InpMagicNumber;
   request.deviation = InpSlippage;
   request.comment = "MartingaleEA";

   // Filling Mode
   request.type_filling = GetFillingMode();

   double price = (type == ORDER_TYPE_BUY) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   request.price = price;

   // Set Initial SL if Hard Stop is enabled
   if(InpStopLossPips > 0)
     {
      double slPoints = InpStopLossPips * GetPipValue();
      if(type == ORDER_TYPE_BUY)
         request.sl = price - (slPoints * _Point);
      else
         request.sl = price + (slPoints * _Point);

      request.sl = NormalizeDouble(request.sl, _Digits);
     }

   if(!OrderSend(request, result))
     {
      Print("OrderSend error: ", result.retcode);
     }
  }

//+------------------------------------------------------------------+
//| Helper: Update TP and SL for Basket                              |
//+------------------------------------------------------------------+
void UpdateTakeProfit(ENUM_POSITION_TYPE type, int count)
  {
   if(count <= 0) return;

   // Calculate Average Price
   double totalVolume = 0;
   double weightedPrice = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket <= 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(PositionGetInteger(POSITION_TYPE) != type) continue;

      double vol = PositionGetDouble(POSITION_VOLUME);
      double price = PositionGetDouble(POSITION_PRICE_OPEN);

      weightedPrice += price * vol;
      totalVolume += vol;
     }

   if(totalVolume == 0) return;
   double avgPrice = weightedPrice / totalVolume;

   // Calculate Target Price
   double tpPoints = 0;

   if(InpUseATR_TP)
     {
      if(CopyBuffer(glHandleATR, 0, 0, 1, glATRBuffer) > 0)
        {
         tpPoints = glATRBuffer[0] * InpATR_Multiplier / _Point; // ATR is in Price, convert to points
        }
      else
         tpPoints = InpTakeProfitPips * GetPipValue(); // Fallback
     }
   else
     {
      tpPoints = InpTakeProfitPips * GetPipValue();
     }

   double newTP = 0;
   if(type == POSITION_TYPE_BUY)
      newTP = avgPrice + (tpPoints * _Point);
   else
      newTP = avgPrice - (tpPoints * _Point);

   newTP = NormalizeDouble(newTP, _Digits);

   // Calculate Hard SL
   double newSL = 0;
   if(InpStopLossPips > 0)
     {
      double slPoints = InpStopLossPips * GetPipValue();
      if(type == POSITION_TYPE_BUY)
         newSL = avgPrice - (slPoints * _Point);
      else
         newSL = avgPrice + (slPoints * _Point);

      newSL = NormalizeDouble(newSL, _Digits);
     }

   // Trailing Stop Logic (Per Position)
   // Actually, Trailing Stop is usually dynamic per tick based on Current Price vs Open Price.
   // But for basket, maybe we want to trail the Average Price?
   // Or standard trailing: If Profit > TrailingStart, Move SL to BreakEven + Step.
   // Let's implement standard individual trailing stop if enabled, separately?
   // Or here? If we update TP, we can also update SL.
   // But standard Trailing moves SL.
   // Let's focus on TP and Hard SL here. Trailing logic is separate or integrated.
   // We will apply the calculated NewSL here. Trailing logic will override it if tighter.

   // Apply to all positions
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket <= 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(PositionGetInteger(POSITION_TYPE) != type) continue;

      double currTP = PositionGetDouble(POSITION_TP);
      double currSL = PositionGetDouble(POSITION_SL);
      double slToSet = (newSL > 0) ? newSL : currSL;

      // Trailing Stop Check
      if(InpTrailingStopPips > 0)
        {
         double currentPrice = (type == POSITION_TYPE_BUY) ? SymbolInfoDouble(_Symbol, SYMBOL_BID) : SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         double trailingPoints = InpTrailingStopPips * GetPipValue();
         double potentialSL = 0;

         if(type == POSITION_TYPE_BUY)
           {
            if(currentPrice - PositionGetDouble(POSITION_PRICE_OPEN) > trailingPoints * _Point)
              {
               potentialSL = currentPrice - (trailingPoints * _Point);
               if(potentialSL > slToSet) slToSet = potentialSL;
              }
           }
         else
           {
            if(PositionGetDouble(POSITION_PRICE_OPEN) - currentPrice > trailingPoints * _Point)
              {
               potentialSL = currentPrice + (trailingPoints * _Point);
               if(slToSet == 0 || potentialSL < slToSet) slToSet = potentialSL;
              }
           }
         slToSet = NormalizeDouble(slToSet, _Digits);
        }

      // Check StopsLevel
      double currentPrice = (type == POSITION_TYPE_BUY) ? SymbolInfoDouble(_Symbol, SYMBOL_BID) : SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      long stopsLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
      double minDist = stopsLevel * _Point;

      // Validation TP
      bool isTPValid = false;
      if(newTP == 0) isTPValid = true; // Removing TP is valid?
      else if(type == POSITION_TYPE_BUY) isTPValid = (newTP > currentPrice + minDist);
      else isTPValid = (newTP < currentPrice - minDist);

      // Validation SL
      bool isSLValid = false;
      if(slToSet == 0) isSLValid = true;
      else if(type == POSITION_TYPE_BUY) isSLValid = (slToSet < currentPrice - minDist);
      else isSLValid = (slToSet > currentPrice + minDist);

      bool modify = false;
      if(isTPValid && MathAbs(currTP - newTP) > _Point) modify = true;
      if(isSLValid && MathAbs(currSL - slToSet) > _Point) modify = true;

      if(modify && isTPValid) // Only modify if TP is valid (SL might be invalid but we prioritize TP here or fail safely)
        {
         MqlTradeRequest request;
         MqlTradeResult result;
         ZeroMemory(request);
         ZeroMemory(result);

         request.action = TRADE_ACTION_SLTP;
         request.position = ticket;
         request.tp = newTP;
         request.sl = (isSLValid) ? slToSet : currSL; // Only update SL if valid

         if(!OrderSend(request, result))
           {
            // Print("TP/SL Modify error: ", result.retcode);
           }
        }
     }
  }

//+------------------------------------------------------------------+
//| Helper: Close All                                                |
//+------------------------------------------------------------------+
void CloseAll()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket <= 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      MqlTradeRequest request;
      MqlTradeResult result;
      ZeroMemory(request);
      ZeroMemory(result);

      request.action = TRADE_ACTION_DEAL;
      request.position = ticket;
      request.symbol = _Symbol;
      request.volume = PositionGetDouble(POSITION_VOLUME);
      request.type = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
      request.magic = InpMagicNumber;
      request.deviation = InpSlippage;
      request.type_filling = GetFillingMode();
      request.price = (request.type == ORDER_TYPE_BUY) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);

      if(!OrderSend(request, result))
        {
         // Error handling or suppression
        }
     }
  }

//+------------------------------------------------------------------+
//| Helper: Get Pip Value (10 for 5 digit, 1 for 4 digit usually)    |
//+------------------------------------------------------------------+
double GetPipValue()
  {
   if(_Digits == 3 || _Digits == 5) return 10.0;
   // Fix for XAUUSD (Gold) which often has 2 digits.
   // 2000.00 -> 1 Pip is usually 0.10 or 1.00.
   // Standard MT4/MT5 convention is 1 Pip = 10 Points.
   // If _Digits=2, Point=0.01. 10 Points = 0.10.
   // If we return 10.0, then 20 Pips = 20 * 10 * 0.01 = 2.00 USD. This is correct/safe.
   if(_Digits == 2) return 10.0;
   return 1.0;
  }

//+------------------------------------------------------------------+
//| Helper: IsNewBar                                                 |
//+------------------------------------------------------------------+
bool IsNewBar()
  {
   datetime currentBarTime = GetTime(0);
   if(glLastBarTime != currentBarTime)
     {
      glLastBarTime = currentBarTime;
      return true;
     }
   return false;
  }

//+------------------------------------------------------------------+
//| Helper: Get Filling Mode                                         |
//+------------------------------------------------------------------+
ENUM_ORDER_TYPE_FILLING GetFillingMode()
  {
   long modes = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((modes & SYMBOL_FILLING_FOK) != 0) return(ORDER_FILLING_FOK);
   if((modes & SYMBOL_FILLING_IOC) != 0) return(ORDER_FILLING_IOC);
   return(ORDER_FILLING_RETURN);
  }

//+------------------------------------------------------------------+
//| Helper: Check Close On Profit (Redundant Close)                  |
//+------------------------------------------------------------------+
void CheckCloseOnProfit(ENUM_POSITION_TYPE type, int count)
  {
   if(count <= 0) return;

   double totalVolume = 0;
   double weightedPrice = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket <= 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(PositionGetInteger(POSITION_TYPE) != type) continue;

      double vol = PositionGetDouble(POSITION_VOLUME);
      double price = PositionGetDouble(POSITION_PRICE_OPEN);

      weightedPrice += price * vol;
      totalVolume += vol;
     }

   if(totalVolume == 0) return;
   double avgPrice = weightedPrice / totalVolume;

   // Calculate Target Price
   double tpPoints = 0;
   if(InpUseATR_TP)
     {
      if(CopyBuffer(glHandleATR, 0, 0, 1, glATRBuffer) > 0)
         tpPoints = glATRBuffer[0] * InpATR_Multiplier / _Point;
      else
         tpPoints = InpTakeProfitPips * GetPipValue();
     }
   else
     {
      tpPoints = InpTakeProfitPips * GetPipValue();
     }

   double targetPrice = 0;
   double currentPrice = (type == POSITION_TYPE_BUY) ? SymbolInfoDouble(_Symbol, SYMBOL_BID) : SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   if(type == POSITION_TYPE_BUY)
      targetPrice = avgPrice + (tpPoints * _Point);
   else
      targetPrice = avgPrice - (tpPoints * _Point);

   // Check if we reached target
   bool close = false;
   if(type == POSITION_TYPE_BUY && currentPrice >= targetPrice) close = true;
   if(type == POSITION_TYPE_SELL && currentPrice <= targetPrice) close = true;

   if(close)
     {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong ticket = PositionGetTicket(i);
         if(ticket <= 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
         if(PositionGetInteger(POSITION_TYPE) != type) continue;

         MqlTradeRequest request;
         MqlTradeResult result;
         ZeroMemory(request);
         ZeroMemory(result);

         request.action = TRADE_ACTION_DEAL;
         request.position = ticket;
         request.symbol = _Symbol;
         request.volume = PositionGetDouble(POSITION_VOLUME);
         request.type = (type == POSITION_TYPE_BUY) ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
         request.magic = InpMagicNumber;
         request.deviation = InpSlippage;
         request.type_filling = GetFillingMode();
         request.price = (type == POSITION_TYPE_BUY) ? SymbolInfoDouble(_Symbol, SYMBOL_BID) : SymbolInfoDouble(_Symbol, SYMBOL_ASK);

         if(!OrderSend(request, result))
           {
            // Print("CloseOnProfit Error: ", result.retcode);
           }
        }
     }
  }

//+------------------------------------------------------------------+
//| Helper: Adjust Lot For Margin                                    |
//+------------------------------------------------------------------+
double AdjustLotForMargin(double freeMargin, double price, ENUM_ORDER_TYPE type)
  {
   double marginPerLot = 0;
   if(!OrderCalcMargin(type, _Symbol, 1.0, price, marginPerLot)) return 0.0;

   if(marginPerLot <= 0) return 0.0;

   // Calculate max volume based on 95% of free margin to be safe
   double maxVol = (freeMargin * 0.95) / marginPerLot;

   return NormalizeLot(maxVol);
  }

//+------------------------------------------------------------------+
//| Helper: Normalize Lot                                            |
//+------------------------------------------------------------------+
double NormalizeLot(double lot)
  {
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double stepLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   if(lot < minLot) lot = minLot; // Might return minLot which is still too expensive, OpenTrade handles this check.
   if(lot > maxLot) lot = maxLot;

   // Round to nearest step instead of floor to allow small multipliers to work
   return(MathRound(lot / stepLot) * stepLot);
  }
