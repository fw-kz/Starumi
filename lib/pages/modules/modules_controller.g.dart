// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'modules_controller.dart';

// **************************************************************************
// StoreGenerator
// **************************************************************************

// ignore_for_file: non_constant_identifier_names, unnecessary_brace_in_string_interps, unnecessary_lambdas, prefer_expression_function_bodies, lines_longer_than_80_chars, avoid_as, avoid_annotating_with_dynamic, no_leading_underscores_for_local_identifiers

mixin _$ModulesController on _ModulesController, Store {
  late final _$initAsyncAction = AsyncAction(
    '_ModulesController.init',
    context: context,
  );

  @override
  Future<void> init() {
    return _$initAsyncAction.run(() => super.init());
  }

  late final _$_ModulesControllerActionController = ActionController(
    name: '_ModulesController',
    context: context,
  );

  @override
  Future<void> _change(void Function() change) {
    final _$actionInfo = _$_ModulesControllerActionController.startAction(
      name: '_ModulesController._change',
    );
    try {
      return super._change(change);
    } finally {
      _$_ModulesControllerActionController.endAction(_$actionInfo);
    }
  }

  @override
  void _forgetSearches() {
    final _$actionInfo = _$_ModulesControllerActionController.startAction(
      name: '_ModulesController._forgetSearches',
    );
    try {
      return super._forgetSearches();
    } finally {
      _$_ModulesControllerActionController.endAction(_$actionInfo);
    }
  }

  @override
  void _replace(AddedModule module) {
    final _$actionInfo = _$_ModulesControllerActionController.startAction(
      name: '_ModulesController._replace',
    );
    try {
      return super._replace(module);
    } finally {
      _$_ModulesControllerActionController.endAction(_$actionInfo);
    }
  }

  @override
  String toString() {
    return '''

    ''';
  }
}
