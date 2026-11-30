//+------------------------------------------------------------------+
//|                                                    RobotRSI.mq5  |
//|  Robot RSI : achat d'un excès de baisse dans une tendance        |
//|  haussière, avec un mode naïf pour comparer les deux règles.     |
//+------------------------------------------------------------------+
#property version     "1.00"
#property description "Achat quand le RSI passe sous 30 alors que la clôture est au-dessus de la MM200."
#property description "Sortie quand le RSI repasse au-dessus de 50. Stop sous le plus bas des 10 dernières bougies."
#property description "Risque fixe en % du compte. Une seule position, achat uniquement."
#property description "ModeNaif = règle naïve « RSI < 30 achat, RSI > 70 vente » sans filtre de tendance."

#include <Trade\Trade.mqh>

//--- paramètres modifiables
input group "Règle RSI (filtrée)"
input int            PeriodeRSI       = 14;        // Période du RSI
input double         SeuilEntree      = 30.0;      // Entrée : le RSI vient de passer sous ce seuil
input double         SeuilSortie      = 50.0;      // Sortie : le RSI repasse au-dessus de ce seuil
input int            PeriodeMoyenne   = 200;       // Période de la moyenne mobile (filtre de tendance)
input ENUM_MA_METHOD TypeMoyenne      = MODE_SMA;  // Type de moyenne mobile

input group "Stop et risque"
input int            BougiesCreux     = 10;        // Nombre de bougies pour le dernier creux (stop)
input int            MargeStopPoints  = 0;         // Marge sous le creux, en points
input double         RisqueParTrade   = 1.0;       // Risque par trade, en % du solde du compte

input group "Mode naïf (comparaison)"
input bool           ModeNaif         = false;     // ModeNaif : RSI < 30 = achat, RSI > 70 = vente, sans filtre
input double         SeuilAchatNaif   = 30.0;      // Mode naïf : seuil d'achat
input double         SeuilVenteNaif   = 70.0;      // Mode naïf : seuil de vente (sortie de l'achat)

input group "Divers"
input ulong          NumeroMagique    = 20261130;  // Numéro magique du robot
input int            GlissementMax    = 10;        // Glissement maximal accepté, en points

//--- variables globales
CTrade   g_trade;
int      g_rsi      = INVALID_HANDLE;
int      g_ma       = INVALID_HANDLE;
datetime g_lastBar  = 0;

//+------------------------------------------------------------------+
int OnInit()
{
   if(PeriodeRSI < 2 || PeriodeMoyenne < 2 || BougiesCreux < 1 ||
      RisqueParTrade <= 0.0 || RisqueParTrade > 10.0 ||
      SeuilEntree <= 0.0 || SeuilSortie <= SeuilEntree || SeuilSortie >= 100.0 ||
      SeuilAchatNaif <= 0.0 || SeuilVenteNaif <= SeuilAchatNaif || SeuilVenteNaif >= 100.0 ||
      MargeStopPoints < 0)
   {
      Print("Paramètres incohérents : vérifie les périodes, les seuils et le risque (0 à 10 %).");
      return(INIT_PARAMETERS_INCORRECT);
   }

   g_rsi = iRSI(_Symbol, _Period, PeriodeRSI, PRICE_CLOSE);
   g_ma  = iMA(_Symbol, _Period, PeriodeMoyenne, 0, TypeMoyenne, PRICE_CLOSE);
   if(g_rsi == INVALID_HANDLE || g_ma == INVALID_HANDLE)
   {
      Print("Impossible de créer les indicateurs RSI / moyenne mobile.");
      return(INIT_FAILED);
   }

   g_trade.SetExpertMagicNumber(NumeroMagique);
   g_trade.SetDeviationInPoints(GlissementMax);
   g_trade.SetTypeFillingBySymbol(_Symbol);

   PrintFormat("RobotRSI démarré sur %s %s | mode %s | risque %.2f %%",
               _Symbol, EnumToString(_Period), ModeNaif ? "NAÏF" : "FILTRÉ (MM)", RisqueParTrade);
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(g_rsi != INVALID_HANDLE) IndicatorRelease(g_rsi);
   if(g_ma  != INVALID_HANDLE) IndicatorRelease(g_ma);
}

//+------------------------------------------------------------------+
//| Toute la logique tourne une fois par bougie, sur les bougies     |
//| CLÔTURÉES (indices 1 et 2) : jamais sur la bougie en cours.      |
//+------------------------------------------------------------------+
void OnTick()
{
   datetime barTime = iTime(_Symbol, _Period, 0);
   if(barTime == 0 || barTime == g_lastBar)
      return;                                   // pas de nouvelle bougie : on ne fait rien

   if(Bars(_Symbol, _Period) < MathMax(PeriodeMoyenne, BougiesCreux) + 3)
      return;

   double rsi[], ma[];
   ArraySetAsSeries(rsi, true);
   ArraySetAsSeries(ma, true);
   if(CopyBuffer(g_rsi, 0, 1, 2, rsi) != 2 || CopyBuffer(g_ma, 0, 1, 1, ma) != 1)
      return;                                   // indicateurs pas encore prêts : on réessaie au tick suivant

   g_lastBar = barTime;                         // une seule décision par bougie

   double rsi1   = rsi[0];                      // RSI de la dernière bougie clôturée
   double rsi2   = rsi[1];                      // RSI de la bougie d'avant
   double close1 = iClose(_Symbol, _Period, 1);
   double ma1    = ma[0];

   //--- 1. une position est ouverte : on regarde seulement la sortie
   ulong ticket;
   if(SelectMyPosition(ticket))
   {
      double niveauSortie = ModeNaif ? SeuilVenteNaif : SeuilSortie;
      if(rsi1 > niveauSortie)
      {
         if(g_trade.PositionClose(ticket, GlissementMax))
            PrintFormat("SORTIE #%I64u | RSI %.2f > %.2f | prix %.5f",
                        ticket, rsi1, niveauSortie, g_trade.ResultPrice());
         else
            PrintFormat("Échec de la sortie #%I64u : %u %s",
                        ticket, g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
      }
      return;                                   // une seule position : pas d'ajout, pas de moyenne à la baisse
   }

   //--- 2. pas de position : on cherche une entrée
   bool signal;
   string raison;
   if(ModeNaif)
   {
      signal = (rsi1 < SeuilAchatNaif);
      raison = StringFormat("naïf : RSI %.2f < %.2f", rsi1, SeuilAchatNaif);
   }
   else
   {
      signal = (rsi2 >= SeuilEntree && rsi1 < SeuilEntree && close1 > ma1);
      raison = StringFormat("RSI passe sous %.2f (%.2f -> %.2f), clôture %.5f > MM %.5f",
                            SeuilEntree, rsi2, rsi1, close1, ma1);
   }

   if(signal)
      OpenBuy(raison);
}

//+------------------------------------------------------------------+
//| Cherche la position de ce robot sur ce symbole                   |
//+------------------------------------------------------------------+
bool SelectMyPosition(ulong &ticket)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
         (ulong)PositionGetInteger(POSITION_MAGIC) == NumeroMagique)
      {
         ticket = t;
         return(true);
      }
   }
   return(false);
}

//+------------------------------------------------------------------+
//| Arrondit un prix vers le bas au pas de cotation du symbole       |
//+------------------------------------------------------------------+
double FloorToTick(double price)
{
   double tick = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tick <= 0.0) tick = _Point;
   return(NormalizeDouble(MathFloor(price / tick) * tick, _Digits));
}

//+------------------------------------------------------------------+
//| Taille de position : perdre au stop = RisqueParTrade % du solde  |
//+------------------------------------------------------------------+
double CalcVolume(double entry, double sl)
{
   double risqueArgent = AccountInfoDouble(ACCOUNT_BALANCE) * RisqueParTrade / 100.0;

   double perteParLot = 0.0;                    // perte pour 1 lot de l'entrée jusqu'au stop
   if(!OrderCalcProfit(ORDER_TYPE_BUY, _Symbol, 1.0, entry, sl, perteParLot))
   {
      Print("Calcul de la perte impossible (OrderCalcProfit).");
      return(0.0);
   }
   perteParLot = MathAbs(perteParLot);
   if(perteParLot <= 0.0)
      return(0.0);

   double pas  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(pas <= 0.0) pas = vmin;

   double vol = MathFloor((risqueArgent / perteParLot) / pas) * pas;   // arrondi VERS LE BAS : jamais plus de risque
   if(vol < vmin)
   {
      PrintFormat("Trade ignoré : le volume minimal (%.2f lot) dépasserait le risque de %.2f %%.", vmin, RisqueParTrade);
      return(0.0);
   }
   vol = MathMin(vol, vmax);

   //--- vérifie la marge disponible
   double marge = 0.0;
   double libre = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(OrderCalcMargin(ORDER_TYPE_BUY, _Symbol, vol, entry, marge) && marge > libre && marge > 0.0)
   {
      vol = MathFloor((vol * libre / marge) / pas) * pas;
      if(vol < vmin)
      {
         Print("Trade ignoré : marge libre insuffisante.");
         return(0.0);
      }
   }

   int volDigits = (int)MathMax(0, MathCeil(-MathLog10(pas)));
   return(NormalizeDouble(vol, volDigits));
}

//+------------------------------------------------------------------+
//| Ouvre l'achat avec son stop (respect du STOPS_LEVEL du broker)   |
//+------------------------------------------------------------------+
void OpenBuy(const string raison)
{
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return;

   //--- stop sous le dernier creux : plus bas des N dernières bougies clôturées
   int idx = iLowest(_Symbol, _Period, MODE_LOW, BougiesCreux, 1);
   if(idx < 0)
      return;
   double creux = iLow(_Symbol, _Period, idx);
   double sl    = creux - MargeStopPoints * _Point;

   //--- distance minimale imposée par le broker (STOPS_LEVEL et FREEZE_LEVEL), comptée depuis le Bid
   long   stopsLevel  = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   long   freezeLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   double distMin     = (double)(MathMax(stopsLevel, freezeLevel) + 1) * _Point;
   if(tick.bid - sl < distMin)
   {
      double ancien = sl;
      sl = tick.bid - distMin;                  // on éloigne le stop ; la taille est recalculée sur ce stop
      PrintFormat("Stop éloigné pour respecter le STOPS_LEVEL : %.5f -> %.5f", ancien, sl);
   }
   sl = FloorToTick(sl);
   if(sl <= 0.0 || sl >= tick.bid)
   {
      Print("Stop invalide : trade ignoré.");
      return;
   }

   double vol = CalcVolume(tick.ask, sl);
   if(vol <= 0.0)
      return;

   string commentaire = ModeNaif ? "RSI naif" : "RSI filtre";
   if(g_trade.Buy(vol, _Symbol, tick.ask, sl, 0.0, commentaire))
      PrintFormat("ACHAT %.2f lot à %.5f | stop %.5f (creux %.5f) | risque %.2f %% | %s",
                  vol, g_trade.ResultPrice(), sl, creux, RisqueParTrade, raison);
   else
      PrintFormat("Échec de l'achat : %u %s", g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
}
//+------------------------------------------------------------------+
