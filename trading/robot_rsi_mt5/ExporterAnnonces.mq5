//+------------------------------------------------------------------+
//|                                             ExporterAnnonces.mq5 |
//|  Script : exporte l'historique du calendrier économique de MT5   |
//|  dans Common\Files\annonces_rsi.csv, pour que RobotRSI évite les  |
//|  annonces aussi dans le testeur de stratégie.                    |
//|  À lancer une fois sur n'importe quel graphique (compte connecté)|
//+------------------------------------------------------------------+
#property version     "1.00"
#property script_show_inputs

input datetime DateDebut = D'2018.01.01';                    // Exporter les annonces depuis cette date
input string   Devises   = "USD,EUR,GBP,JPY,CHF,CAD,AUD,NZD,CNY"; // Devises à exporter
input ENUM_CALENDAR_EVENT_IMPORTANCE ImportanceMin = CALENDAR_IMPORTANCE_MODERATE; // Importance minimale exportée
input string   Fichier   = "annonces_rsi.csv";               // Nom du fichier (dossier Common\Files)

void OnStart()
{
   int h = FileOpen(Fichier, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE)
   {
      PrintFormat("Impossible de créer %s (erreur %d)", Fichier, GetLastError());
      return;
   }
   FileWriteString(h, "date;devise;importance;nom\r\n");

   string devises[];
   int nDev = StringSplit(Devises, ',', devises);
   int total = 0;
   datetime fin = TimeTradeServer() + 30 * 86400;
   for(int c = 0; c < nDev; c++)
   {
      string dev = devises[c];
      StringTrimLeft(dev);
      StringTrimRight(dev);
      StringToUpper(dev);
      MqlCalendarValue vals[];
      if(!CalendarValueHistory(vals, DateDebut, fin, NULL, dev))
      {
         PrintFormat("%s : calendrier indisponible (erreur %d)", dev, GetLastError());
         continue;
      }
      for(int i = 0; i < ArraySize(vals); i++)
      {
         MqlCalendarEvent ev;
         if(!CalendarEventById(vals[i].event_id, ev))
            continue;
         if(ev.type == CALENDAR_TYPE_HOLIDAY || ev.importance < ImportanceMin)
            continue;
         string nom = ev.name;
         StringReplace(nom, ";", ",");
         FileWriteString(h, StringFormat("%s;%s;%d;%s\r\n",
                         TimeToString(vals[i].time, TIME_DATE | TIME_MINUTES), dev, (int)ev.importance, nom));
         total++;
      }
   }
   FileClose(h);
   PrintFormat("%d annonces exportées dans Common\\Files\\%s", total, Fichier);
   Alert(StringFormat("ExporterAnnonces : %d annonces exportées.", total));
}
//+------------------------------------------------------------------+
