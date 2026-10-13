CREATE VIRTUAL TABLE tabs_search USING fts5(text, tokenize='trigram remove_diacritics 1');
INSERT INTO tabs_search(rowid,text) SELECT rowid,title || ' ' || COALESCE(url,'') FROM tabs;
CREATE TRIGGER tabs_search_insert AFTER INSERT ON tabs BEGIN
  INSERT INTO tabs_search(rowid,text) VALUES(new.rowid,new.title || ' ' || COALESCE(new.url,''));
END;
CREATE TRIGGER tabs_search_delete AFTER DELETE ON tabs BEGIN
  DELETE FROM tabs_search WHERE rowid=old.rowid;
END;
CREATE TRIGGER tabs_search_update AFTER UPDATE OF title,url ON tabs
WHEN old.title IS NOT new.title OR old.url IS NOT new.url BEGIN
  DELETE FROM tabs_search WHERE rowid=old.rowid;
  INSERT INTO tabs_search(rowid,text) VALUES(new.rowid,new.title || ' ' || COALESCE(new.url,''));
END;

CREATE VIRTUAL TABLE visits_search USING fts5(text, tokenize='trigram remove_diacritics 1');
INSERT INTO visits_search(rowid,text) SELECT rowid,title || ' ' || url FROM visits;
CREATE TRIGGER visits_search_insert AFTER INSERT ON visits BEGIN
  INSERT INTO visits_search(rowid,text) VALUES(new.rowid,new.title || ' ' || new.url);
END;
CREATE TRIGGER visits_search_delete AFTER DELETE ON visits BEGIN
  DELETE FROM visits_search WHERE rowid=old.rowid;
END;
CREATE TRIGGER visits_search_update AFTER UPDATE OF title,url ON visits
WHEN old.title IS NOT new.title OR old.url IS NOT new.url BEGIN
  DELETE FROM visits_search WHERE rowid=old.rowid;
  INSERT INTO visits_search(rowid,text) VALUES(new.rowid,new.title || ' ' || new.url);
END;

CREATE VIRTUAL TABLE commands_search USING fts5(text, tokenize='trigram remove_diacritics 1');
INSERT INTO commands_search(rowid,text) SELECT rowid,title FROM commands;
CREATE TRIGGER commands_search_insert AFTER INSERT ON commands BEGIN
  INSERT INTO commands_search(rowid,text) VALUES(new.rowid,new.title);
END;
CREATE TRIGGER commands_search_delete AFTER DELETE ON commands BEGIN
  DELETE FROM commands_search WHERE rowid=old.rowid;
END;
CREATE TRIGGER commands_search_update AFTER UPDATE OF title ON commands
WHEN old.title IS NOT new.title BEGIN
  DELETE FROM commands_search WHERE rowid=old.rowid;
  INSERT INTO commands_search(rowid,text) VALUES(new.rowid,new.title);
END;
