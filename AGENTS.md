Wenn ein Task abgeschlossen ist, am Ende genau einmal committen und pushen, mit einer passenden Commit-Message.

Das Addon nur installieren, wenn sich dabei master ändert. Das gilt, wenn der Task direkt auf master liegt oder ein Branch nach master gemergt wird. Auf einem anderen Branch nur committen und pushen, nicht installieren.

Zum Installieren den Installationsordner aus der lokalen `.env` lesen (`WOW_ADDON_DIR`). Das alte Addon dort löschen und die aktuelle Version hineinkopieren. `.git` nicht mitkopieren. Die `.env` nicht committen und nicht mitkopieren.

Wenn keine `.env` da ist oder `WOW_ADDON_DIR` leer ist, nicht kopieren und eine Warnung ausgeben.

Die Abhängigkeiten Shortest Path Forever, Questie und QuestieDB liegen im Spielordner unter `Interface/AddOns`, also an derselben Stelle, an der auch dieses Addon installiert wird: `ShortestPathForever`, `Questie` und `QuestieDB` sind Nachbarordner von `WOW_ADDON_DIR`. Dort nachsehen, wenn deren Code oder Daten gebraucht werden.
