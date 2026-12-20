(module
  (func (export "seconds") (param $minutes i32) (result i32)
    (i32.mul (local.get $minutes) (i32.const 60))))
