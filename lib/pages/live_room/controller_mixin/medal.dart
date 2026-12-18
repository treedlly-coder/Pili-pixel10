part of 'package:PiliPlus/pages/live_room/controller.dart';

mixin _LiveMedalMixin on GetxController, _LiveDataMixin {
  late bool hasMedal = false;
  late final medal = Rxn<UinfoMedal>();
  late final FansMedalController medalController = Get.putOrFind(
    () => FansMedalController(roomId: roomId, targetId: ruid),
    tag: heroTag,
  );

  late final String fansPanelUrl =
      'https://live.bilibili.com/p/html/live-app-fanspanel/index.html?roomId=$roomId&anchorId=$ruid&room_id=$roomId&anchor_id=$ruid';

  Future<bool> getUserMedal() async {
    if (isControllerClosed || ruid == null) return false;

    final res = await LiveHttp.userMedalInfo(uid: mid, upId: ruid!);
    if (res case Success(:final response)) {
      _handleMedalInfo(response);
      return true;
    } else {
      return false;
    }
  }

  void _handleMedalInfo(Medal response) {
    hasMedal = response.hasMedal;
    medal.value = response.currShow;
  }

  @override
  void onClose() {
    if (!isInPipMode.value) {
      Get.delete<FansMedalController>(tag: heroTag);
    }
    super.onClose();
  }
}
