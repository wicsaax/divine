import 'package:sembast_web/sembast_web.dart';

Future<Database> openHistoryDatabase() =>
    databaseFactoryWeb.openDatabase('divine_history');
