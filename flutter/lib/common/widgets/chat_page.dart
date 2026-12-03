import 'package:dash_chat_2/dash_chat_2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/pages/tan_comum.dart';
import 'package:flutter_hbb/models/chat_model.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

import '../../mobile/pages/home_page.dart';

enum ChatPageType {
  mobileMain,
  desktopCM,
}

class ChatPage extends StatelessWidget implements PageShape {
  late final ChatModel chatModel;
  final ChatPageType? type;

  ChatPage({ChatModel? chatModel, this.type}) {
    this.chatModel = chatModel ?? gFFI.chatModel;
  }

  @override
  final title = translate("Chat");

  @override
  final icon = unreadTopRightBuilder(gFFI.chatModel.mobileUnreadSum);

  @override
  final appBarActions = [
    PopupMenuButton<MessageKey>(
        tooltip: "",
        icon: unreadTopRightBuilder(gFFI.chatModel.mobileUnreadSum,
            icon: Icon(Icons.group)),
        itemBuilder: (context) {
          // only mobile need [appBarActions], just bind gFFI.chatModel
          final chatModel = gFFI.chatModel;
          return chatModel.messages.entries.map((entry) {
            final key = entry.key;
            final user = entry.value.chatUser;
            final client = gFFI.serverModel.clients
                .firstWhereOrNull((e) => e.id == key.connId);
            final connected =
                gFFI.serverModel.clients.any((e) => e.id == key.connId);
            return PopupMenuItem<MessageKey>(
              child: Row(
                children: [
                  Icon(
                          key.isOut
                              ? Icons.call_made_rounded
                              : Icons.call_received_rounded,
                          color: kTanLaranja)
                      .marginOnly(right: 6),
                  Text("${user.firstName}   ${user.id}"),
                  if (connected)
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color.fromARGB(255, 46, 205, 139)),
                    ).marginSymmetric(horizontal: 2),
                  if (client != null)
                    unreadMessageCountBuilder(client.unreadChatMessageCount)
                        .marginOnly(left: 4)
                ],
              ),
              value: key,
            );
          }).toList();
        },
        onSelected: (key) {
          gFFI.chatModel.changeCurrentKey(key);
        })
  ];

  @override
  Widget build(BuildContext context) {
    final c = TanCores.of(context);
    return ChangeNotifierProvider.value(
      value: chatModel,
      child: Container(
        color: c.fundo,
        child: Consumer<ChatModel>(
          builder: (context, chatModel, child) {
            final readOnly = type == ChatPageType.mobileMain &&
                    (chatModel.currentKey.connId == ChatModel.clientModeID ||
                        gFFI.serverModel.clients.every((e) =>
                            e.id != chatModel.currentKey.connId ||
                            chatModel.currentUser == null)) ||
                type == ChatPageType.desktopCM &&
                    gFFI.serverModel.clients
                            .firstWhereOrNull(
                                (e) => e.id == chatModel.currentKey.connId)
                            ?.disconnected ==
                        true;
            final chatBody = Stack(
              children: [
                LayoutBuilder(builder: (context, constraints) {
                  final chat = DashChat(
                    onSend: chatModel.send,
                    currentUser: chatModel.me,
                    messages: chatModel
                            .messages[chatModel.currentKey]?.chatMessages ??
                        [],
                    readOnly: readOnly,
                    inputOptions: InputOptions(
                      focusNode: chatModel.inputNode,
                      textController: chatModel.textController,
                      inputTextStyle: tanTexto(context, size: 13),
                      inputDecoration: InputDecoration(
                        isDense: true,
                        hintText: 'Escreva uma mensagem...',
                        hintStyle: tanTexto(context, size: 12.5, cor: c.dica),
                        filled: true,
                        fillColor: c.bloco,
                        contentPadding: const EdgeInsets.all(10),
                        border: OutlineInputBorder(
                          borderRadius: kTanRaioPeca,
                          borderSide: BorderSide(color: c.linha, width: 1),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: kTanRaioPeca,
                          borderSide: BorderSide(color: c.linha, width: 1),
                        ),
                        focusedBorder: const OutlineInputBorder(
                          borderRadius: kTanRaioPeca,
                          borderSide:
                              BorderSide(color: kTanLaranja, width: 1.5),
                        ),
                      ),
                      sendButtonBuilder: defaultSendButton(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 0),
                        color: kTanLaranja,
                        icon: Icons.send_rounded,
                      ),
                    ),
                    messageOptions: MessageOptions(
                      showOtherUsersAvatar: false,
                      showOtherUsersName: false,
                      textColor: c.texto,
                      maxWidth: constraints.maxWidth * 0.72,
                      messageTextBuilder: (message, _, __) {
                        final isOwnMessage = message.user.id.isBlank!;
                        return Column(
                          crossAxisAlignment: isOwnMessage
                              ? CrossAxisAlignment.end
                              : CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              message.text,
                              style: tanTexto(
                                context,
                                size: 13,
                                cor: isOwnMessage ? Colors.white : c.texto,
                              ),
                            ),
                            Text(
                              "${message.createdAt.hour}:${message.createdAt.minute.toString().padLeft(2, '0')}",
                              style: tanTexto(
                                context,
                                size: 10,
                                cor: isOwnMessage
                                    ? Colors.white70
                                    : c.textoVar,
                              ),
                            ).marginOnly(top: 3),
                          ],
                        );
                      },
                      messageDecorationBuilder:
                          (message, previousMessage, nextMessage) {
                        final isOwnMessage = message.user.id.isBlank!;
                        return defaultMessageDecoration(
                          color: isOwnMessage ? kTanAzul : c.bloco,
                          borderTopLeft: 4,
                          borderTopRight: 4,
                          borderBottomRight: isOwnMessage ? 1 : 4,
                          borderBottomLeft: isOwnMessage ? 4 : 1,
                        );
                      },
                    ),
                  ).workaroundFreezeLinuxMint();
                  return SelectionArea(child: chat);
                }),
              ],
            ).paddingOnly(bottom: 8);

            if (type == ChatPageType.desktopCM) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 9),
                    decoration: BoxDecoration(
                      color: c.painel,
                      border: Border(bottom: BorderSide(color: c.linha)),
                    ),
                    child: const TanTitulo('Chat com o técnico', size: 13),
                  ),
                  Expanded(child: chatBody),
                ],
              );
            }
            return chatBody;
          },
        ),
      ),
    );
  }
}
