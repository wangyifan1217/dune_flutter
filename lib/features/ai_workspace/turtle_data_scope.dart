const turtleScopeSchema = {
  'type': 'string',
  'enum': ['mine', 'accessible'],
  'description': '默认 mine 仅本人。“我的、自己、个人”必须用 mine，结果为空也不能扩大范围。明确要求他人、团队或全部可见资料时用 accessible，仍按当前账号权限过滤。后续读取沿用原查询范围。',
};

String turtleDataScope(Map<String, dynamic> args) =>
    args['scope'] == 'accessible' ? 'accessible' : 'mine';

const turtleAccessDescription =
    '用户问能否查看别人资料时先调用此工具核实。superviseAll 表示全员，canViewOthers 表示可查看授权范围内他人。不能根据空列表、查询失败或模型自身限制推断需要授权。';
