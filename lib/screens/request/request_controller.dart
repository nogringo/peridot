import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/storage/app_storage.dart';

class RequestController extends Controller {
  BunkerRequest? request;
  bool isLoading = true;

  App? get app => Repository.bunker.apps
      .where((app) => app.appPubkey == request!.originalRequest.appPubkey)
      .firstOrNull;
  bool isJsonCopied = false;

  bool get isRequestPending => request!.status == BunkerRequestStatus.pending;
  bool get isRequestBlocked => request!.status == BunkerRequestStatus.blocked;
  bool get isRequestProcessed =>
      request!.status == BunkerRequestStatus.processed;

  RequestController(String requestId) {
    _loadRequest(requestId);
  }

  Future<void> _loadRequest(String requestId) async {
    request = await Repository.to.requestLog.get(requestId);
    isLoading = false;
    update();
  }

  void copyJson(String json) async {
    if (isJsonCopied) return;
    Clipboard.setData(ClipboardData(text: json));
    isJsonCopied = true;
    update();
    await Future.delayed(Duration(seconds: 2));
    isJsonCopied = false;
    update();
  }

  void allowOnce(BuildContext context) {
    Navigator.pop(context);

    Repository.bunker.processRequest(request!.originalRequest);
  }

  void rejectOnce(BuildContext context) async {
    Navigator.pop(context);

    Repository.bunker.rejectRequest(request!.originalRequest);

    request!.status = BunkerRequestStatus.blocked;
    await Repository.to.requestLog.put(request!);
  }

  void allowForever(BuildContext context) async {
    Navigator.pop(context);

    Repository.bunker.allowForever(
      command: request!.originalRequest.commandString,
      app: app!,
    );

    for (final pendingRequest in await _pendingLikeThisOne()) {
      Repository.bunker.processRequest(pendingRequest.originalRequest);
    }
  }

  void rejectForever(BuildContext context) async {
    Navigator.pop(context);

    Repository.bunker.rejectForever(
      command: request!.originalRequest.commandString,
      app: app!,
    );

    for (final pendingRequest in await _pendingLikeThisOne()) {
      Repository.bunker.rejectRequest(pendingRequest.originalRequest);
      pendingRequest.status = BunkerRequestStatus.blocked;
      Repository.to.requestLog.put(pendingRequest);
    }
  }

  /// The pending requests of the app with the command of [request].
  Future<List<BunkerRequest>> _pendingLikeThisOne() =>
      Repository.to.requestLog.find(
        RequestQuery(
          appPubkey: request!.originalRequest.appPubkey,
          status: BunkerRequestStatus.pending,
          command: request!.originalRequest.commandString,
        ),
      );

  Future<void> deleteRequest(BuildContext context) async {
    Navigator.pop(context);

    await Repository.to.requestLog.delete([request!.originalRequest.id]);
  }
}
