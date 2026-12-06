&&syntax

# Definition
## Absolute
- `&&:a`
- `&&:a:b:c`
## Relative
- `&&b`
- `&&b:c`
## Synonym
- `&&:a &&synonym`
	- First definition will be used for relative path building

## Workers
- `&&@lander` marks the defined node as a worker at its normal relative path.
- Use `&&@:person:lander` to define a worker at an absolute path.
- `&@lander` assigns Lander as a worker and looks for definitions marked as workers. Use `&@:person:lander` to select an exact worker path.

# Dependencies
- Resolving these references support partial matches
	- `&a:b` matches with `&&a:v1:b`
## Is part of
- `TaskA is part of &b`
## Is used by
- `TaskA is used by &b&`
