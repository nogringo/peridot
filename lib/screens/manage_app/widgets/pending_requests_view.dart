import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/screens/manage_app/manage_app_controller.dart';
import 'package:peridot/widgets/border_area_view.dart';
import 'package:sembast/sembast.dart';
import 'package:peridot/utils/translate_permission.dart';

class PendingRequestsView extends StatelessWidget {
  final ManageAppController controller;

  const PendingRequestsView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final requestsStore = stringMapStoreFactory.store('requests');

    final finder = Finder(
      sortOrders: [SortOrder('date', false)],
      filter: Filter.custom((record) {
        final req = BunkerRequest.fromJson(
          record.value as Map<String, dynamic>,
        );

        if (req.status != BunkerRequestStatus.pending) return false;

        final appPubkey = req.originalRequest.appPubkey;

        final currentApp = controller.app;
        if (currentApp == null) return false;

        return appPubkey == currentApp.appPubkey;
      }),
    );

    final pendingRequestsStream = requestsStore
        .query(finder: finder)
        .onSnapshots(Repository.to.db);

    return StreamBuilder(
      stream: pendingRequestsStream,
      builder: (context, snapshot) {
        List<BunkerRequest> requests = [];

        if (snapshot.hasData) {
          requests.addAll(
            snapshot.data!.values.map((e) => BunkerRequest.fromJson(e)),
          );
        }

        if (requests.isEmpty) return Container();

        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: BorderAreaView(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Text(
                    l10n.pendingRequestsCount(requests.length),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                ...requests.map((req) {
                  return ListTile(
                    title: Text(
                      translatePermission(
                        context,
                        req.originalRequest.commandString,
                      ),
                    ),
                    subtitle: Text(
                      DateFormat.yMMMMd(l10n.localeName)
                          .add_Hms()
                          .format(req.date),
                    ),
                    // trailing: IconButton(
                    //   onPressed: () {},
                    //   icon: Icon(Icons.more_vert), // TODO add popup
                    // ),
                    onTap: () =>
                        controller.openReqScreen(context, req.originalRequest),
                  );
                }),
                if (requests.isNotEmpty) SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }
}
