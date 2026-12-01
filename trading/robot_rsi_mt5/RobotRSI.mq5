//+------------------------------------------------------------------+
//|                                                    RobotRSI.mq5  |
//|  Robot RSI : achat d'un excès de baisse dans une tendance        |
//|  haussière, avec un mode naïf pour comparer les deux règles.     |
//+------------------------------------------------------------------+
#property version     "1.33"
#property description "Achat quand le RSI passe sous 30 alors que la clôture est au-dessus de la MM200."
#property description "Sortie quand le RSI repasse au-dessus de 50. Stop sous le plus bas des 10 dernières bougies."
#property description "Risque fixe en % du compte. Une seule position, achat uniquement."
#property description "ModeNaif = règle naïve « RSI < 30 achat, RSI > 70 vente » sans filtre de tendance."
#property description "Protection gap : aucune position gardée pendant une fermeture du marché, pas d'entrée à l'ouverture."
#property description "Annonces économiques : aucun trade pendant les annonces, reprise au moins 1 h après."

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

input group "Break-even"
input bool           BreakEven         = true;     // Mettre le stop au prix d'entrée quand le trade gagne assez
input double         BreakEvenPips     = 40.0;     // Gain (en pips) au-delà duquel le stop passe au prix d'entrée
input double         BreakEvenMargePips = 2.0;     // Stop placé à entrée + ces pips (couvre spread et commission ; 0 = pile à l'entrée)
input int            TaillePipPoints   = 0;        // Taille d'un pip en points (0 = auto : 10 points si 3 ou 5 décimales)

input group "Mode naïf (comparaison)"
input bool           ModeNaif         = false;     // ModeNaif : RSI < 30 = achat, RSI > 70 = vente, sans filtre
input double         SeuilAchatNaif   = 30.0;      // Mode naïf : seuil d'achat
input double         SeuilVenteNaif   = 70.0;      // Mode naïf : seuil de vente (sortie de l'achat)

input group "Protection contre les gaps"
input bool           FermerAvantCloture    = true; // Fermer la position avant chaque fermeture du marché (nuit, week-end)
input int            MinutesAvantCloture   = 15;   // Fermer combien de minutes avant la fermeture
input bool           PasDEntreeALOuverture = true; // Pas d'entrée juste après l'ouverture du marché
input int            MinutesApresOuverture = 30;   // Pas d'entrée pendant ces minutes après l'ouverture
input int            PauseIgnoreeMinutes   = 5;    // Une pause de cotation plus courte que ça ne compte pas comme une fermeture

input group "Annonces économiques"
input bool           FiltrerAnnonces       = true;  // Ne pas trader autour des annonces économiques
input ENUM_CALENDAR_EVENT_IMPORTANCE ImportanceMin = CALENDAR_IMPORTANCE_HIGH; // Importance minimale des annonces prises en compte
input int            MinutesAvantAnnonce   = 30;    // Pas d'entrée, et position fermée, à partir de ces minutes avant l'annonce
input int            MinutesApresAnnonce   = 60;    // Pas d'entrée pendant ces minutes après l'annonce (60 minimum)
input bool           FermerAvantAnnonce    = true;  // Fermer la position avant l'annonce
input string         DevisesSupplementaires = "";   // Autres devises à surveiller, ex. "USD,EUR" (en plus de celles du symbole)
input string         FichierAnnonces       = "annonces_rsi.csv"; // Testeur : fichier d'annonces (dossier Common\Files)

input group "Divers"
input ulong          NumeroMagique    = 20261130;  // Numéro magique du robot
input int            GlissementMax    = 10;        // Glissement maximal accepté, en points

//--- variables globales
CTrade   g_trade;
int      g_rsi      = INVALID_HANDLE;
int      g_ma       = INVALID_HANDLE;
datetime g_lastBar  = 0;
long     g_news[];                              // heures des annonces suivies (heure serveur, en secondes), triées
bool     g_newsOk      = false;                 // calendrier chargé avec succès
datetime g_newsRefresh = 0;                     // prochaine mise à jour du calendrier (en direct)
string   g_devises[];                           // devises surveillées

//+------------------------------------------------------------------+
int OnInit()
{
   if(PeriodeRSI < 2 || PeriodeMoyenne < 2 || BougiesCreux < 1 ||
      RisqueParTrade <= 0.0 || RisqueParTrade > 10.0 ||
      SeuilEntree <= 0.0 || SeuilSortie <= SeuilEntree || SeuilSortie >= 100.0 ||
      SeuilAchatNaif <= 0.0 || SeuilVenteNaif <= SeuilAchatNaif || SeuilVenteNaif >= 100.0 ||
      MargeStopPoints < 0 || MinutesAvantCloture < 1 || MinutesApresOuverture < 0 || PauseIgnoreeMinutes < 0 ||
      MinutesAvantAnnonce < 0 || MinutesApresAnnonce < 60 ||
      BreakEvenPips <= 0.0 || BreakEvenMargePips < 0.0 || BreakEvenMargePips >= BreakEvenPips || TaillePipPoints < 0)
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

   if(FiltrerAnnonces)
   {
      PreparerDevises();
      if(MQLInfoInteger(MQL_TESTER))
      {
         // le calendrier économique n'existe pas dans le testeur : on lit le fichier exporté par ExporterAnnonces
         if(!ChargerFichierAnnonces())
         {
            PrintFormat("Fichier d'annonces « %s » introuvable dans Common\\Files : lance d'abord le script "
                        "ExporterAnnonces sur un graphique, ou mets FiltrerAnnonces = false.", FichierAnnonces);
            return(INIT_FAILED);
         }
      }
      else
         ChargerCalendrier();
   }

   EventSetTimer(30);                           // la protection gap est vérifiée aussi sans tick

   PrintFormat("RobotRSI démarré sur %s %s | mode %s | risque %.2f %%",
               _Symbol, EnumToString(_Period), ModeNaif ? "NAÏF" : "FILTRÉ (MM)", RisqueParTrade);
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   if(g_rsi != INVALID_HANDLE) IndicatorRelease(g_rsi);
   if(g_ma  != INVALID_HANDLE) IndicatorRelease(g_ma);
}

//+------------------------------------------------------------------+
//| Toute la logique tourne une fois par bougie, sur les bougies     |
//| CLÔTURÉES (indices 1 et 2) : jamais sur la bougie en cours.      |
//+------------------------------------------------------------------+
void OnTimer()
{
   GardeBreakEven();
   GardeGap();
   GardeAnnonces();
}

//+------------------------------------------------------------------+
void OnTick()
{
   GardeBreakEven();                            // à chaque tick : stop au prix d'entrée dès +40 pips
   GardeGap();                                  // fermer avant la fermeture du marché
   GardeAnnonces();                             // et avant une annonce économique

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

   if(signal && EntreeAutorisee())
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

   int volDigits = (int)MathMax(0.0, MathCeil(-MathLog10(pas)));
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
   double distMin     = (double)((stopsLevel > freezeLevel ? stopsLevel : freezeLevel) + 1) * _Point;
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

//+------------------------------------------------------------------+
//| PROTECTION CONTRE LES GAPS                                       |
//| Un gap se produit quand le marché rouvre loin de son dernier     |
//| prix (nuit, week-end, pause). Un stop ne s'exécute qu'au premier |
//| prix disponible : la perte peut alors dépasser 1 %.              |
//| Parade : aucune position ouverte pendant une fermeture, et pas   |
//| d'entrée dans les premières minutes après une réouverture.       |
//+------------------------------------------------------------------+

//--- début de la journée (00:00 heure serveur) d'un instant donné
datetime DebutJour(datetime t)
{
   long s = (long)t;
   return((datetime)(s - s % 86400));
}

//--- session de cotation n° i du jour qui commence à 'jour', en heures absolues
bool Session(datetime jour, uint i, datetime &debut, datetime &fin)
{
   MqlDateTime dt;
   TimeToStruct(jour, dt);
   datetime f, t;
   if(!SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)dt.day_of_week, i, f, t))
      return(false);
   long fs = (long)f, ts = (long)t;
   if(ts <= fs) ts += 86400;                    // session qui passe minuit
   debut = (datetime)((long)jour + fs);
   fin   = (datetime)((long)jour + ts);
   return(true);
}

//--- le marché est-il ouvert maintenant ? Si oui : début et fin du bloc de cotation CONTINU en cours
//    (les sessions qui s'enchaînent, à une petite pause près, forment un seul bloc)
bool BlocDeCotation(datetime maintenant, datetime &debutBloc, datetime &finBloc)
{
   datetime d, f;
   bool ouvert = false;
   for(int j = -1; j <= 0 && !ouvert; j++)      // aujourd'hui, et hier (session qui a passé minuit)
   {
      datetime jour = DebutJour(maintenant) + j * 86400;
      for(uint i = 0; Session(jour, i, d, f); i++)
         if(maintenant >= d && maintenant < f) { debutBloc = d; finBloc = f; ouvert = true; break; }
   }
   if(!ouvert)
      return(false);

   int pause = PauseIgnoreeMinutes * 60;
   //--- prolonger la fin tant qu'une session suivante démarre sans vraie pause
   for(int n = 0; n < 30; n++)
   {
      bool prolonge = false;
      for(int j = 0; j <= 1; j++)
      {
         datetime jour = DebutJour(finBloc) + j * 86400;
         for(uint i = 0; Session(jour, i, d, f); i++)
            if(d <= finBloc + pause && f > finBloc) { finBloc = f; prolonge = true; }
      }
      if(!prolonge) break;
   }
   //--- reculer le début de la même façon
   for(int n = 0; n < 30; n++)
   {
      bool recule = false;
      for(int j = -1; j <= 0; j++)
      {
         datetime jour = DebutJour(debutBloc) + j * 86400;
         for(uint i = 0; Session(jour, i, d, f); i++)
            if(f >= debutBloc - pause && d < debutBloc) { debutBloc = d; recule = true; }
      }
      if(!recule) break;
   }
   return(true);
}

//--- ferme la position si la fermeture du marché approche
void GardeGap()
{
   if(!FermerAvantCloture)
      return;
   ulong ticket;
   if(!SelectMyPosition(ticket))
      return;
   datetime maintenant = TimeTradeServer(), debut, fin;
   if(!BlocDeCotation(maintenant, debut, fin))
      return;                                   // marché fermé : aucun ordre possible
   if(fin - maintenant > 7 * 86400)
      return;                                   // marché continu (ex. crypto 24/7) : pas de fermeture à craindre
   if(fin - maintenant <= MinutesAvantCloture * 60)
   {
      if(g_trade.PositionClose(ticket, GlissementMax))
         PrintFormat("SORTIE #%I64u | protection gap : le marché ferme à %s | prix %.5f",
                     ticket, TimeToString(fin, TIME_DATE | TIME_MINUTES), g_trade.ResultPrice());
      else
         PrintFormat("Échec de la sortie avant fermeture #%I64u : %u %s",
                     ticket, g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
   }
}

//--- une nouvelle entrée est-elle permise à cet instant ?
bool EntreeAutorisee()
{
   datetime maintenant = TimeTradeServer(), debut, fin;
   if(FiltrerAnnonces)
   {
      MajAnnonces();
      if(!g_newsOk)
      {
         Print("Signal ignoré : calendrier économique indisponible (sécurité : pas de trade à l'aveugle).");
         return(false);
      }
      datetime quand;
      if(AnnonceEntre(maintenant - MinutesApresAnnonce * 60,
                      maintenant + MinutesAvantAnnonce * 60 + PeriodSeconds(_Period), quand))
      {
         PrintFormat("Signal ignoré : annonce économique à %s (pas d'entrée de %d min avant à %d min après).",
                     TimeToString(quand, TIME_DATE | TIME_MINUTES), MinutesAvantAnnonce, MinutesApresAnnonce);
         return(false);
      }
   }
   if(!BlocDeCotation(maintenant, debut, fin))
   {
      Print("Signal ignoré : marché fermé.");
      return(false);
   }
   if(PasDEntreeALOuverture && maintenant - debut < MinutesApresOuverture * 60)
   {
      PrintFormat("Signal ignoré : ouverture du marché à %s, moins de %d min.",
                  TimeToString(debut, TIME_DATE | TIME_MINUTES), MinutesApresOuverture);
      return(false);
   }
   if(FermerAvantCloture && fin - maintenant <= 7 * 86400 &&
      fin - maintenant <= MinutesAvantCloture * 60 + PeriodSeconds(_Period))
   {
      PrintFormat("Signal ignoré : le marché ferme à %s, trop tôt pour garder un trade.",
                  TimeToString(fin, TIME_DATE | TIME_MINUTES));
      return(false);
   }
   return(true);
}
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| ANNONCES ÉCONOMIQUES                                             |
//| Pas de trade pendant une annonce : le prix peut sauter le stop.  |
//| On ferme avant, et on n'entre à nouveau qu'au moins 1 h après,   |
//| quand on a vu comment l'annonce a fait réagir le marché.         |
//| En direct : calendrier économique de MetaTrader 5.               |
//| Testeur : fichier exporté par le script ExporterAnnonces.        |
//+------------------------------------------------------------------+
void AjouterDevise(string c)
{
   StringTrimLeft(c);
   StringTrimRight(c);
   StringToUpper(c);
   if(StringLen(c) != 3)
      return;
   for(int i = 0; i < ArraySize(g_devises); i++)
      if(g_devises[i] == c)
         return;
   int n = ArraySize(g_devises);
   ArrayResize(g_devises, n + 1);
   g_devises[n] = c;
}

void PreparerDevises()
{
   ArrayResize(g_devises, 0);
   AjouterDevise(SymbolInfoString(_Symbol, SYMBOL_CURRENCY_BASE));
   AjouterDevise(SymbolInfoString(_Symbol, SYMBOL_CURRENCY_PROFIT));
   string extra[];
   int n = StringSplit(DevisesSupplementaires, ',', extra);
   for(int i = 0; i < n; i++)
      AjouterDevise(extra[i]);
   string liste = "";
   for(int i = 0; i < ArraySize(g_devises); i++)
      liste += (i > 0 ? ", " : "") + g_devises[i];
   PrintFormat("Annonces surveillées : devises %s, importance minimale %s", liste, EnumToString(ImportanceMin));
}

bool DeviseSuivie(string c)
{
   StringTrimLeft(c);
   StringTrimRight(c);
   for(int i = 0; i < ArraySize(g_devises); i++)
      if(g_devises[i] == c)
         return(true);
   return(false);
}

void AjouterAnnonce(datetime t)
{
   int n = ArraySize(g_news);
   ArrayResize(g_news, n + 1, 1000);
   g_news[n] = (long)t;
}

//--- en direct : les annonces d'hier à dans 3 jours, mises à jour toutes les heures
bool ChargerCalendrier()
{
   datetime maintenant = TimeTradeServer();
   ArrayResize(g_news, 0);
   bool ok = true;
   for(int c = 0; c < ArraySize(g_devises); c++)
   {
      MqlCalendarValue vals[];
      if(!CalendarValueHistory(vals, maintenant - 86400, maintenant + 3 * 86400, NULL, g_devises[c]))
      {
         ok = false;
         continue;
      }
      for(int i = 0; i < ArraySize(vals); i++)
      {
         MqlCalendarEvent ev;
         if(!CalendarEventById(vals[i].event_id, ev))
            continue;
         if(ev.type == CALENDAR_TYPE_HOLIDAY || ev.importance < ImportanceMin)
            continue;
         AjouterAnnonce(vals[i].time);
      }
   }
   ArraySort(g_news);
   g_newsOk = ok;
   g_newsRefresh = maintenant + (ok ? 3600 : 60);
   if(!ok)
      PrintFormat("Calendrier économique indisponible (erreur %d) : aucune entrée tant qu'il ne répond pas.", GetLastError());
   return(ok);
}

//--- testeur : lignes « AAAA.MM.JJ HH:MM;DEVISE;IMPORTANCE;NOM »
bool ChargerFichierAnnonces()
{
   int h = FileOpen(FichierAnnonces, FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE)
      return(false);
   ArrayResize(g_news, 0);
   while(!FileIsEnding(h))
   {
      string ligne = FileReadString(h);
      string champs[];
      if(StringSplit(ligne, ';', champs) < 3)
         continue;
      if(!DeviseSuivie(champs[1]))
         continue;
      if(StringToInteger(champs[2]) < (long)ImportanceMin)
         continue;
      datetime t = StringToTime(champs[0]);
      if(t > 0)
         AjouterAnnonce(t);
   }
   FileClose(h);
   ArraySort(g_news);
   g_newsOk = true;
   g_newsRefresh = D'3000.01.01';
   PrintFormat("%d annonces chargées depuis %s", ArraySize(g_news), FichierAnnonces);
   return(true);
}

void MajAnnonces()
{
   if(FiltrerAnnonces && !MQLInfoInteger(MQL_TESTER) && TimeTradeServer() >= g_newsRefresh)
      ChargerCalendrier();
}

//--- y a-t-il une annonce entre a et b ? (recherche dichotomique, le tableau est trié)
bool AnnonceEntre(datetime a, datetime b, datetime &quand)
{
   int lo = 0, hi = ArraySize(g_news);
   while(lo < hi)
   {
      int mid = (lo + hi) / 2;
      if(g_news[mid] < (long)a) lo = mid + 1;
      else                hi = mid;
   }
   if(lo < ArraySize(g_news) && g_news[lo] <= (long)b)
   {
      quand = (datetime)g_news[lo];
      return(true);
   }
   return(false);
}

//--- ferme la position quand une annonce approche
void GardeAnnonces()
{
   if(!FiltrerAnnonces || !FermerAvantAnnonce)
      return;
   MajAnnonces();
   ulong ticket;
   if(!SelectMyPosition(ticket))
      return;
   datetime maintenant = TimeTradeServer(), quand;
   if(!AnnonceEntre(maintenant - MinutesApresAnnonce * 60, maintenant + MinutesAvantAnnonce * 60, quand))
      return;
   if(g_trade.PositionClose(ticket, GlissementMax))
      PrintFormat("SORTIE #%I64u | annonce économique à %s | prix %.5f",
                  ticket, TimeToString(quand, TIME_DATE | TIME_MINUTES), g_trade.ResultPrice());
   else
      PrintFormat("Échec de la sortie avant annonce #%I64u : %u %s",
                  ticket, g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
}
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| BREAK-EVEN                                                       |
//| Dès que le trade gagne BreakEvenPips, le stop monte au prix      |
//| d'entrée + BreakEvenMargePips : le trade ne peut plus perdre,    |
//| sauf saut de prix brutal au-delà du stop.                        |
//| Vérifié à chaque tick (c'est une protection, pas une décision).  |
//+------------------------------------------------------------------+
double TaillePip()
{
   if(TaillePipPoints > 0)
      return(TaillePipPoints * _Point);
   return((_Digits == 3 || _Digits == 5) ? 10.0 * _Point : _Point);
}

void GardeBreakEven()
{
   if(!BreakEven)
      return;
   ulong ticket;
   if(!SelectMyPosition(ticket))
      return;

   double entree = PositionGetDouble(POSITION_PRICE_OPEN);
   double slActuel = PositionGetDouble(POSITION_SL);
   double tp = PositionGetDouble(POSITION_TP);
   double pip = TaillePip();
   double nouveauSL = FloorToTick(entree + BreakEvenMargePips * pip);
   if(slActuel >= nouveauSL)
      return;                                   // déjà au break-even (ou mieux)

   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(bid - entree < BreakEvenPips * pip)
      return;                                   // pas encore assez de gain

   //--- le nouveau stop doit respecter la distance minimale du broker
   long   stopsLevel  = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   long   freezeLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   double distMin     = (double)((stopsLevel > freezeLevel ? stopsLevel : freezeLevel) + 1) * _Point;
   if(bid - nouveauSL < distMin)
      return;                                   // trop près pour le broker : on réessaie au tick suivant

   if(g_trade.PositionModify(ticket, nouveauSL, tp))
      PrintFormat("BREAK-EVEN #%I64u | gain %.1f pips | stop %.5f -> %.5f (entrée %.5f + %.1f pips)",
                  ticket, (bid - entree) / pip, slActuel, nouveauSL, entree, BreakEvenMargePips);
   else
      PrintFormat("Échec du break-even #%I64u : %u %s",
                  ticket, g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
}
//+------------------------------------------------------------------+
