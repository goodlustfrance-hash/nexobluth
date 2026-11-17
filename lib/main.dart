import 'package:flutter/widgets.dart';

import 'ui/nexo_app.dart';
import 'ui/mesh_home.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const NexoApp(home: MeshHome()));
}
